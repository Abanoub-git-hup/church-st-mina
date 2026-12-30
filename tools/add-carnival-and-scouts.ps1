<#
.SYNOPSIS
  Processes F:\كارنافال delete (300 photos) as a new deduplicated Drive album + 25 web highlights,
  and merges F:\كشافة (53 photos) into خدمة الكشافة (deduplicated against existing 50) + refreshes 25 web highlights.
#>
$ErrorActionPreference = "Stop"

$csharp = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;

public class PhotoRec
{
    public string FullPath { get; set; }
    public string Name { get; set; }
    public string Fp { get; set; }
    public ulong DHash { get; set; }
    public double Quality { get; set; }
    public bool Ok { get; set; }
}

public static class ExtraAlbumProc
{
    public static int Hamming(ulong a, ulong b) { ulong x = a ^ b; int c = 0; while (x != 0) { x &= (x - 1); c++; } return c; }

    private static void FixExif(Image img)
    {
        if (Array.IndexOf(img.PropertyIdList, 0x0112) < 0) return;
        try {
            int v = BitConverter.ToUInt16(img.GetPropertyItem(0x0112).Value, 0);
            if (v == 2) img.RotateFlip(RotateFlipType.RotateNoneFlipX);
            else if (v == 3) img.RotateFlip(RotateFlipType.Rotate180FlipNone);
            else if (v == 4) img.RotateFlip(RotateFlipType.Rotate180FlipX);
            else if (v == 5) img.RotateFlip(RotateFlipType.Rotate90FlipX);
            else if (v == 6) img.RotateFlip(RotateFlipType.Rotate90FlipNone);
            else if (v == 7) img.RotateFlip(RotateFlipType.Rotate270FlipX);
            else if (v == 8) img.RotateFlip(RotateFlipType.Rotate270FlipNone);
        } catch {}
    }

    private static string FastFp(string path, long size)
    {
        using (var sha = SHA256.Create())
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 32768))
        {
            byte[] buf = new byte[Math.Min(65536, (int)Math.Min(size, 65536))];
            int r1 = fs.Read(buf, 0, Math.Min(32768, buf.Length));
            int r2 = 0;
            if (size > 65536) { fs.Seek(-32768, SeekOrigin.End); r2 = fs.Read(buf, 32768, 32768); }
            byte[] sb = BitConverter.GetBytes(size);
            sha.TransformBlock(sb, 0, sb.Length, null, 0);
            sha.TransformFinalBlock(buf, 0, r1 + r2);
            return BitConverter.ToString(sha.Hash).Replace("-", "");
        }
    }

    public static PhotoRec Analyze(string fullPath, string name)
    {
        var p = new PhotoRec { FullPath = fullPath, Name = name, Ok = false };
        try {
            var fi = new FileInfo(fullPath);
            if (fi.Length < 4096) return p;
            p.Fp = FastFp(fullPath, fi.Length);
            using (var fs = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var img = Image.FromStream(fs, false, false))
            {
                FixExif(img);
                if (img.Width < 300 || img.Height < 220) return p;
                using (var small = new Bitmap(9, 8, PixelFormat.Format24bppRgb))
                {
                    using (var g = Graphics.FromImage(small)) { g.InterpolationMode = InterpolationMode.Bilinear; g.DrawImage(img, 0, 0, 9, 8); }
                    var bd = small.LockBits(new Rectangle(0, 0, 9, 8), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                    try {
                        byte[] buf = new byte[bd.Stride * 8];
                        Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                        ulong h = 0; int bit = 0;
                        for (int y = 0; y < 8; y++) {
                            int row = y * bd.Stride;
                            for (int x = 0; x < 8; x++) {
                                int i1 = row + x * 3, i2 = row + (x + 1) * 3;
                                int g1 = (buf[i1 + 2] * 30 + buf[i1 + 1] * 59 + buf[i1] * 11) / 100;
                                int g2 = (buf[i2 + 2] * 30 + buf[i2 + 1] * 59 + buf[i2] * 11) / 100;
                                if (g1 > g2) h |= (1UL << bit);
                                bit++;
                            }
                        }
                        p.DHash = h;
                    } finally { small.UnlockBits(bd); }
                }
                double mp = Math.Min(4.0, (img.Width * (double)img.Height) / 1000000.0);
                p.Quality = mp * (img.Width >= img.Height ? 1.08 : 1.0);
                p.Ok = true;
            }
        } catch {}
        return p;
    }

    public static List<PhotoRec> AnalyzeBatch(string[] paths, string[] names)
    {
        var arr = new PhotoRec[paths.Length];
        Parallel.For(0, paths.Length, new ParallelOptions { MaxDegreeOfParallelism = 3 }, i => { arr[i] = Analyze(paths[i], names[i]); });
        return new List<PhotoRec>(arr);
    }

    public static int[] SaveJpg(string src, string dst, int maxDim, long q)
    {
        using (var fs = new FileStream(src, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var img = Image.FromStream(fs, false, false))
        {
            FixExif(img);
            int w = img.Width, h = img.Height;
            double s = (w > maxDim || h > maxDim) ? Math.Min((double)maxDim / w, (double)maxDim / h) : 1.0;
            int nw = Math.Max(1, (int)Math.Round(w * s)), nh = Math.Max(1, (int)Math.Round(h * s));
            using (var bmp = new Bitmap(nw, nh, PixelFormat.Format24bppRgb))
            using (var g = Graphics.FromImage(bmp))
            {
                g.CompositingQuality = CompositingQuality.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.DrawImage(img, 0, 0, nw, nh);
                ImageCodecInfo jpg = null;
                foreach (var c in ImageCodecInfo.GetImageDecoders()) if (c.FormatID == ImageFormat.Jpeg.Guid) { jpg = c; break; }
                var ep = new EncoderParameters(1); ep.Param[0] = new EncoderParameter(Encoder.Quality, q);
                bmp.Save(dst, jpg, ep);
            }
            return new int[] { nw, nh };
        }
    }
}
"@
Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Drawing"

$imgExts = @('.jpg','.jpeg','.png','.webp','.bmp','.gif')
$baseDrive = "C:\Users\HP\projects\church-st-mina-drive-ready\01-ألبومات-الأحداث-والقداسات"
$webRoot = "C:\Users\HP\projects\church-st-mina\media\albums"

# 1) Process F:\كارنافال delete (300 photos -> max 150 unique in Drive + 25 on website)
$carnSrc = "F:\كارنافال delete"
$carnFiles = Get-ChildItem -LiteralPath $carnSrc -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $imgExts -contains $_.Extension.ToLower() } | Sort-Object Name
Write-Output ("Analyzing F:\كارنافال delete ({0} photos)..." -f $carnFiles.Count)
$cAnal = [ExtraAlbumProc]::AnalyzeBatch([string[]]($carnFiles | ForEach-Object { $_.FullName }), [string[]]($carnFiles | ForEach-Object { $_.Name })) | Where-Object { $_.Ok }

$fpSet = New-Object 'System.Collections.Generic.HashSet[string]'
$cExact = New-Object System.Collections.Generic.List[object]
$cDup = 0
foreach ($a in $cAnal) { if ($fpSet.Add($a.Fp)) { $cExact.Add($a) } else { $cDup++ } }

$cClusters = New-Object System.Collections.Generic.List[object]
$cNear = 0
foreach ($a in ($cExact | Sort-Object Quality -Descending)) {
    $hit = $false
    foreach ($r in $cClusters) { if ([ExtraAlbumProc]::Hamming($a.DHash, $r.DHash) -le 12) { $hit = $true; $cNear++; break } }
    if (-not $hit) { $cClusters.Add($a) }
}
$cOrdered = $cClusters | Sort-Object Name
$cKeep = New-Object System.Collections.Generic.List[object]
if ($cOrdered.Count -le 150) { foreach ($x in $cOrdered) { $cKeep.Add($x) } }
else {
    for ($i = 0; $i -lt 150; $i++) {
        $idx = [int][math]::Round($i * ($cOrdered.Count - 1) / 149.0)
        $cKeep.Add($cOrdered[$idx])
    }
}

$carnDriveDir = Join-Path $baseDrive "كرنفال الكنيسة"
if (Test-Path -LiteralPath $carnDriveDir) { Remove-Item -LiteralPath $carnDriveDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $carnDriveDir | Out-Null
$cBytes = 0; $k = 0
foreach ($it in $cKeep) {
    $k++
    $dst = Join-Path $carnDriveDir ("church-carnival-{0:D3}.jpg" -f $k)
    [void][ExtraAlbumProc]::SaveJpg($it.FullPath, $dst, 1600, 84L)
    $cBytes += (Get-Item -LiteralPath $dst).Length
}

$carnWebDir = Join-Path $webRoot "church-carnival"
if (Test-Path -LiteralPath $carnWebDir) { Remove-Item -LiteralPath $carnWebDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $carnWebDir | Out-Null
$cTake = [math]::Min(25, $cKeep.Count)
$carnWebMeta = New-Object System.Collections.Generic.List[object]
for ($i = 0; $i -lt $cTake; $i++) {
    $idx = if ($cTake -eq 1) { 0 } else { [int][math]::Round($i * ($cKeep.Count - 1) / [double]($cTake - 1)) }
    $fn = ("church-carnival-{0:D2}.jpg" -f ($i + 1))
    $dst = Join-Path $carnWebDir $fn
    $dims = [ExtraAlbumProc]::SaveJpg($cKeep[$idx].FullPath, $dst, 1080, 78L)
    $carnWebMeta.Add([PSCustomObject]@{ webPath="media/albums/church-carnival/$fn"; designPath="../media/albums/church-carnival/$fn"; width=$dims[0]; height=$dims[1]; caption="كرنفال الكنيسة ($($i+1))" })
}
Write-Output ("Carnival done: Drive {0} ({1:N1} MB), dup:{2}, nearDup:{3}, Web:{4}" -f $cKeep.Count, ($cBytes/1MB), $cDup, $cNear, $carnWebMeta.Count)

# 2) Merge F:\كشافة (53 photos) into خدمة الكشافة (deduplicated against existing 50)
$scoutsDriveDir = Join-Path $baseDrive "خدمة الكشافة"
$existingScouts = Get-ChildItem -LiteralPath $scoutsDriveDir -Filter "*.jpg" | Sort-Object Name
$exHashes = New-Object System.Collections.Generic.List[uint64]
foreach ($ef in $existingScouts) {
    $ar = [ExtraAlbumProc]::Analyze($ef.FullName, $ef.Name)
    if ($ar.Ok) { $exHashes.Add($ar.DHash) }
}

$newScoutsFiles = Get-ChildItem -LiteralPath "F:\كشافة" -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $imgExts -contains $_.Extension.ToLower() } | Sort-Object Name
Write-Output ("Analyzing F:\كشافة ({0} photos) to merge with existing {1}..." -f $newScoutsFiles.Count, $existingScouts.Count)
$sAnal = [ExtraAlbumProc]::AnalyzeBatch([string[]]($newScoutsFiles | ForEach-Object { $_.FullName }), [string[]]($newScoutsFiles | ForEach-Object { $_.Name })) | Where-Object { $_.Ok }

$sAdded = 0; $sDup = 0; $nextNum = $existingScouts.Count
foreach ($sa in $sAnal) {
    $hit = $false
    foreach ($eh in $exHashes) { if ([ExtraAlbumProc]::Hamming($sa.DHash, $eh) -le 12) { $hit = $true; $sDup++; break } }
    if ($hit) { continue }
    $exHashes.Add($sa.DHash)
    $nextNum++
    $dst = Join-Path $scoutsDriveDir ("scouts-{0:D3}.jpg" -f $nextNum)
    [void][ExtraAlbumProc]::SaveJpg($sa.FullPath, $dst, 1600, 84L)
    $sAdded++
}

# Refresh 25 evenly distributed web highlights for خدمة الكشافة
$allScoutsNow = Get-ChildItem -LiteralPath $scoutsDriveDir -Filter "*.jpg" | Sort-Object Name
$scoutsMB = [math]::Round((($allScoutsNow | Measure-Object Length -Sum).Sum) / 1MB, 2)
$scoutsWebDir = Join-Path $webRoot "scouts"
if (Test-Path -LiteralPath $scoutsWebDir) { Remove-Item -LiteralPath $scoutsWebDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $scoutsWebDir | Out-Null
$sTake = [math]::Min(25, $allScoutsNow.Count)
$scoutsWebMeta = New-Object System.Collections.Generic.List[object]
for ($i = 0; $i -lt $sTake; $i++) {
    $idx = if ($sTake -eq 1) { 0 } else { [int][math]::Round($i * ($allScoutsNow.Count - 1) / [double]($sTake - 1)) }
    $fn = ("scouts-{0:D2}.jpg" -f ($i + 1))
    $dst = Join-Path $scoutsWebDir $fn
    $dims = [ExtraAlbumProc]::SaveJpg($allScoutsNow[$idx].FullName, $dst, 1080, 78L)
    $scoutsWebMeta.Add([PSCustomObject]@{ webPath="media/albums/scouts/$fn"; designPath="../media/albums/scouts/$fn"; width=$dims[0]; height=$dims[1]; caption="خدمة الكشافة ($($i+1))" })
}
Write-Output ("Scouts merged: +{0} new unique photos (skipped {1} dup) -> total {2} ({3} MB)" -f $sAdded, $sDup, $allScoutsNow.Count, $scoutsMB)

# 3) Update data/albums-manifest.json
$mPath = "C:\Users\HP\projects\church-st-mina\data\albums-manifest.json"
$manifest = Get-Content -LiteralPath $mPath -Raw -Encoding UTF8 | ConvertFrom-Json
$newEvents = New-Object System.Collections.Generic.List[object]
$addedCarn = $false
foreach ($ev in $manifest.events) {
    if ($ev.slug -eq 'church-carnival') { continue }
    if ($ev.slug -eq 'scouts') {
        $ev.rawCount = 50 + $newScoutsFiles.Count
        $ev.nearDuplicatesRemoved = $sDup
        $ev.driveCount = $allScoutsNow.Count
        $ev.driveMB = $scoutsMB
        $ev.webHighlights = $scoutsWebMeta
        $newEvents.Add($ev)
        # Add كرنفال الكنيسة right after
        $newEvents.Add([PSCustomObject]@{
            slug = 'church-carnival'
            title = 'كرنفال الكنيسة'
            category = 'sunday'
            categoryLabel = 'مدارس الأحد'
            rawCount = $carnFiles.Count
            exactDuplicatesRemoved = $cDup
            nearDuplicatesRemoved = $cNear
            driveCount = $cKeep.Count
            driveMB = [math]::Round($cBytes / 1MB, 2)
            driveFolderName = 'كرنفال الكنيسة'
            driveUrl = ''
            webHighlights = $carnWebMeta
        })
        $addedCarn = $true
    } else {
        $newEvents.Add($ev)
    }
}
$manifest.events = $newEvents
$manifest.summary.eventsCount = $newEvents.Count
$manifest.summary.totalDrivePhotos = ($newEvents | ForEach-Object { $_.driveCount } | Measure-Object -Sum).Sum
$manifest.summary.totalWebHighlights = ($newEvents | ForEach-Object { $_.webHighlights.Count } | Measure-Object -Sum).Sum

$json = $manifest | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($mPath, $json, (New-Object System.Text.UTF8Encoding($false)))

cd "c:\Users\HP\projects\church-st-mina"
node tools/wire-albums-gallery.js
if ($LASTEXITCODE -eq 0) { node tools/build-preview.js }
if ($LASTEXITCODE -eq 0) { node tools/build-attend.js }

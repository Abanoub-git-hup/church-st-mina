<#
.SYNOPSIS
  Extracts 5 chronological building stages from F:\صور مراحل المبانى\ and F:\صور افتتاح الكنيسة\
  (read-only, EXIF-corrected, dHash deduplicated) into media/history/<stage>/,
  copies the 23 building videos (F:\فيديو مراحل المبانى) into Drive-ready folder,
  and writes data/history-stages.json.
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

public class HistPhoto
{
    public string FullPath { get; set; }
    public string Name { get; set; }
    public ulong DHash { get; set; }
    public double Quality { get; set; }
    public bool Ok { get; set; }
}

public static class HistProc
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

    public static HistPhoto Analyze(string fullPath, string name)
    {
        var p = new HistPhoto { FullPath = fullPath, Name = name, Ok = false };
        try {
            var fi = new FileInfo(fullPath);
            if (fi.Length < 4096) return p;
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
                p.Quality = mp * (img.Width >= img.Height ? 1.1 : 1.0);
                p.Ok = true;
            }
        } catch {}
        return p;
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

$imgExts = @('.jpg','.jpeg','.png','.webp','.bmp')
$webHistRoot = "C:\Users\HP\projects\church-st-mina\media\history"
if (Test-Path -LiteralPath $webHistRoot) { Remove-Item -LiteralPath $webHistRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $webHistRoot | Out-Null

$stages = @(
    @{
        id = 'stage-land'
        badge = 'المرحلة الأولى'
        year = 'قبل 2007'
        title = 'أرض الكنيسة وبداية الحلم'
        desc = 'لقطات نادرة لأرض الكنيسة قبل بدء أعمال الحفر والتأسيس.'
        dirs = @('F:\صور مراحل المبانى\1- ارض الكنيسة')
        take = 8
        preSample = 30
    }
    @{
        id = 'stage-2007'
        badge = 'المرحلة الثانية'
        year = '2007'
        title = 'التأسيس والخرسانة وبناء الهيكل'
        desc = 'مراحل الحفر والشدات الخشبية والأعمدة وصب الأسقف وبناء جدران الكنيسة خلال عام 2007.'
        dirs = @('F:\صور مراحل المبانى\2007')
        take = 12
        preSample = 48
    }
    @{
        id = 'stage-opening'
        badge = 'المرحلة الثالثة'
        year = 'ديسمبر 2007 – 2008'
        title = 'افتتاح الكنيسة وأول الصلوات'
        desc = 'فرحة افتتاح الكنيسة في 29 ديسمبر 2007 وأول القداسات والصلوات داخل المبنى الجديد.'
        dirs = @('F:\صور افتتاح الكنيسة', 'F:\صور مراحل المبانى\2008')
        take = 12
        preSample = 48
    }
    @{
        id = 'stage-2009-2010'
        badge = 'المرحلة الرابعة'
        year = '2009 – 2010'
        title = 'استكمال المباني والتشطيبات'
        desc = 'تطور أعمال التشطيب والتجهيزات الداخلية والخارجية للمبنى خلال عامي 2009 و2010.'
        dirs = @('F:\صور مراحل المبانى\2009', 'F:\صور مراحل المبانى\2010')
        take = 10
        preSample = 40
    }
    @{
        id = 'stage-2011'
        badge = 'المرحلة الخامسة'
        year = '2011 وما بعدها'
        title = 'الكنيسة مكتملة في أبهى صورها'
        desc = 'مشاهد متكاملة لصحن الكنيسة والهيكل والأيقونات وامتلاء بيت الله بالمصلين.'
        dirs = @('F:\صور مراحل المبانى\صور حتي 29-12-2011', 'F:\صور مراحل المبانى\صور الكنيسة')
        take = 12
        preSample = 48
    }
)

$globalHashes = New-Object System.Collections.Generic.List[uint64]
$outStages = New-Object System.Collections.Generic.List[object]
$totalSaved = 0
$totalBytes = 0

foreach ($st in $stages) {
    $raw = New-Object System.Collections.Generic.List[object]
    foreach ($d in $st.dirs) {
        if (Test-Path -LiteralPath $d) {
            $fs = Get-ChildItem -LiteralPath $d -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $imgExts -contains $_.Extension.ToLower() } | Sort-Object FullName
            foreach ($f in $fs) { $raw.Add($f) }
        }
    }
    if ($raw.Count -eq 0) { continue }

    # Pre-sample evenly across timeline
    $cands = New-Object System.Collections.Generic.List[object]
    if ($raw.Count -le $st.preSample) { foreach ($x in $raw) { $cands.Add($x) } }
    else {
        for ($i = 0; $i -lt $st.preSample; $i++) {
            $idx = [int][math]::Round($i * ($raw.Count - 1) / [double]($st.preSample - 1))
            $cands.Add($raw[$idx])
        }
    }

    Write-Output ("Stage [{0}]: {1} raw -> {2} sampled..." -f $st.title, $raw.Count, $cands.Count)
    $uniq = New-Object System.Collections.Generic.List[object]
    foreach ($c in $cands) {
        $a = [HistProc]::Analyze($c.FullName, $c.Name)
        if (-not $a.Ok) { continue }
        $hit = $false
        foreach ($gh in $globalHashes) {
            if ([HistProc]::Hamming($a.DHash, $gh) -le 11) { $hit = $true; break }
        }
        if ($hit) { continue }
        $globalHashes.Add($a.DHash)
        $uniq.Add($a)
    }

    $stageDir = Join-Path $webHistRoot $st.id
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
    $take = [math]::Min($st.take, $uniq.Count)
    $photosMeta = New-Object System.Collections.Generic.List[object]
    for ($k = 0; $k -lt $take; $k++) {
        $idx = if ($take -eq 1) { 0 } else { [int][math]::Round($k * ($uniq.Count - 1) / [double]($take - 1)) }
        $fn = ("{0}-{1:D2}.jpg" -f $st.id, ($k + 1))
        $dst = Join-Path $stageDir $fn
        $dims = [HistProc]::SaveJpg($uniq[$idx].FullPath, $dst, 1200, 82L)
        $totalBytes += (Get-Item -LiteralPath $dst).Length
        $photosMeta.Add([PSCustomObject]@{
            webPath = "media/history/$($st.id)/$fn"
            designPath = "../media/history/$($st.id)/$fn"
            width = $dims[0]
            height = $dims[1]
            caption = "$($st.title) — $($st.year) ($($k + 1))"
        })
    }
    $totalSaved += $photosMeta.Count
    $outStages.Add([PSCustomObject]@{
        id = $st.id
        badge = $st.badge
        year = $st.year
        title = $st.title
        desc = $st.desc
        rawCount = $raw.Count
        photos = $photosMeta
    })
    Write-Output ("  -> Exported {0} unique photos" -f $photosMeta.Count)
}

# Copy the 23 building videos (clean Arabic names) into Drive-ready folder
$vidSrc = "F:\فيديو مراحل المبانى"
$vidDst = "C:\Users\HP\projects\church-st-mina-drive-ready\02-تاريخ-وبناء-وافتتاح-الكنيسة\فيديو مراحل البناء (2007-2008)"
New-Item -ItemType Directory -Force -Path $vidDst | Out-Null
$vidMeta = New-Object System.Collections.Generic.List[object]
if (Test-Path -LiteralPath $vidSrc) {
    $vFiles = Get-ChildItem -LiteralPath $vidSrc -File | Sort-Object LastWriteTime
    foreach ($vf in $vFiles) {
        Copy-Item -LiteralPath $vf.FullName -Destination (Join-Path $vidDst $vf.Name) -Force
        $vidMeta.Add([PSCustomObject]@{
            name = $vf.BaseName
            fileName = $vf.Name
            date = $vf.LastWriteTime.ToString("yyyy-MM-dd")
            mb = [math]::Round($vf.Length / 1MB, 2)
        })
    }
}
Write-Output ("Copied {0} building videos to Drive package" -f $vidMeta.Count)

$outObj = [PSCustomObject]@{
    generatedAt = (Get-Date).ToString("o")
    totalPhotos = $totalSaved
    totalMB = [math]::Round($totalBytes / 1MB, 2)
    stages = $outStages
    videos = $vidMeta
}
$mPath = "C:\Users\HP\projects\church-st-mina\data\history-stages.json"
[System.IO.File]::WriteAllText($mPath, ($outObj | ConvertTo-Json -Depth 6), (New-Object System.Text.UTF8Encoding($false)))
Write-Output ("DONE: {0} historical stage photos ({1:N1} MB) + {2} building videos" -f $totalSaved, ($totalBytes/1MB), $vidMeta.Count)

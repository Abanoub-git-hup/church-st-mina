<#
.SYNOPSIS
  Builds the complete, clean, deduplicated, high-quality Church Google Drive Package
  from F:\ (STRICTLY READ-ONLY) into c:\Users\HP\projects\church-st-mina-drive-ready\
  AND exports 6 best unique highlight photos per event into media/albums/<slug>/ for the website.
  - Auto-fixes EXIF orientation (no upside-down or rotated photos).
  - Removes 100% exact duplicates (fast fingerprint) across all events.
  - Removes near-duplicate / burst shots within each event via 64-bit dHash (Hamming <= 12).
  - Keeps only the sharpest photo from each burst cluster.
  - High-quality Drive compression: max 1600px, JPEG quality 84.
  - Copies Books (كتب ابونا كيرلس) & Hymns (ترانيم) cleanly.
#>

param(
    [string]$MediaRoot = "F:\",
    [string]$DriveOutRoot = "c:\Users\HP\projects\church-st-mina-drive-ready",
    [string]$WebAlbumsRoot = "c:\Users\HP\projects\church-st-mina\media\albums",
    [string]$ManifestOut = "c:\Users\HP\projects\church-st-mina\data\albums-manifest.json",
    [int]$HammingThreshold = 12,
    [int]$DriveMaxDim = 1600,
    [int]$WebMaxDim = 1280,
    [int]$WebHighlightsPerEvent = 6
)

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

public class PhotoInfo
{
    public string FullPath { get; set; }
    public string Name { get; set; }
    public long Size { get; set; }
    public int Width { get; set; }
    public int Height { get; set; }
    public string Fingerprint { get; set; }
    public ulong DHash { get; set; }
    public double Sharpness { get; set; }
    public double QualityScore { get; set; }
    public bool Ok { get; set; }
}

public static class AlbumProcessor
{
    public static int Hamming(ulong a, ulong b)
    {
        ulong x = a ^ b;
        int c = 0;
        while (x != 0) { x &= (x - 1); c++; }
        return c;
    }

    private static void ApplyExifOrientation(Image img)
    {
        const int exifOrientationId = 0x0112;
        if (Array.IndexOf(img.PropertyIdList, exifOrientationId) < 0) return;
        try
        {
            var prop = img.GetPropertyItem(exifOrientationId);
            int val = BitConverter.ToUInt16(prop.Value, 0);
            if (val == 2) img.RotateFlip(RotateFlipType.RotateNoneFlipX);
            else if (val == 3) img.RotateFlip(RotateFlipType.Rotate180FlipNone);
            else if (val == 4) img.RotateFlip(RotateFlipType.Rotate180FlipX);
            else if (val == 5) img.RotateFlip(RotateFlipType.Rotate90FlipX);
            else if (val == 6) img.RotateFlip(RotateFlipType.Rotate90FlipNone);
            else if (val == 7) img.RotateFlip(RotateFlipType.Rotate270FlipX);
            else if (val == 8) img.RotateFlip(RotateFlipType.Rotate270FlipNone);
        }
        catch { }
    }

    private static string FastFingerprint(string path, long size)
    {
        using (var sha = SHA256.Create())
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 32768))
        {
            byte[] buf = new byte[Math.Min(65536, (int)Math.Min(size, 65536))];
            int r1 = fs.Read(buf, 0, Math.Min(32768, buf.Length));
            int r2 = 0;
            if (size > 65536)
            {
                fs.Seek(-32768, SeekOrigin.End);
                r2 = fs.Read(buf, 32768, 32768);
            }
            byte[] sb = BitConverter.GetBytes(size);
            sha.TransformBlock(sb, 0, sb.Length, null, 0);
            sha.TransformFinalBlock(buf, 0, r1 + r2);
            return BitConverter.ToString(sha.Hash).Replace("-", "");
        }
    }

    public static PhotoInfo Analyze(string fullPath, string name)
    {
        var p = new PhotoInfo { FullPath = fullPath, Name = name, Ok = false };
        try
        {
            var fi = new FileInfo(fullPath);
            p.Size = fi.Length;
            if (p.Size < 4096) return p;
            p.Fingerprint = FastFingerprint(fullPath, p.Size);

            using (var fs = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var img = Image.FromStream(fs, false, false))
            {
                ApplyExifOrientation(img);
                p.Width = img.Width;
                p.Height = img.Height;
                if (p.Width < 300 || p.Height < 220) return p;

                // 64-bit dHash
                using (var small = new Bitmap(9, 8, PixelFormat.Format24bppRgb))
                {
                    using (var g = Graphics.FromImage(small))
                    {
                        g.InterpolationMode = InterpolationMode.Bilinear;
                        g.DrawImage(img, 0, 0, 9, 8);
                    }
                    BitmapData bd = small.LockBits(new Rectangle(0, 0, 9, 8), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                    try
                    {
                        int stride = bd.Stride;
                        byte[] buf = new byte[stride * 8];
                        Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                        ulong h = 0; int bit = 0;
                        for (int y = 0; y < 8; y++)
                        {
                            int row = y * stride;
                            for (int x = 0; x < 8; x++)
                            {
                                int i1 = row + x * 3;
                                int i2 = row + (x + 1) * 3;
                                int g1 = (buf[i1 + 2] * 30 + buf[i1 + 1] * 59 + buf[i1] * 11) / 100;
                                int g2 = (buf[i2 + 2] * 30 + buf[i2 + 1] * 59 + buf[i2] * 11) / 100;
                                if (g1 > g2) h |= (1UL << bit);
                                bit++;
                            }
                        }
                        p.DHash = h;
                    }
                    finally { small.UnlockBits(bd); }
                }

                // Sharpness on 48x48
                using (var samp = new Bitmap(48, 48, PixelFormat.Format24bppRgb))
                {
                    using (var g = Graphics.FromImage(samp))
                    {
                        g.InterpolationMode = InterpolationMode.Bilinear;
                        g.DrawImage(img, 0, 0, 48, 48);
                    }
                    BitmapData bd = samp.LockBits(new Rectangle(0, 0, 48, 48), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                    try
                    {
                        int stride = bd.Stride;
                        byte[] buf = new byte[stride * 48];
                        Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                        int[,] gray = new int[48, 48];
                        for (int y = 0; y < 48; y++)
                        {
                            int row = y * stride;
                            for (int x = 0; x < 48; x++)
                            {
                                int idx = row + x * 3;
                                gray[y, x] = (buf[idx + 2] * 30 + buf[idx + 1] * 59 + buf[idx] * 11) / 100;
                            }
                        }
                        double grad = 0;
                        for (int y = 1; y < 47; y++)
                            for (int x = 1; x < 47; x++)
                                grad += Math.Abs(gray[y, x + 1] - gray[y, x - 1]) + Math.Abs(gray[y + 1, x] - gray[y - 1, x]);
                        p.Sharpness = Math.Round(grad / (46.0 * 46.0), 2);
                    }
                    finally { samp.UnlockBits(bd); }
                }

                double mp = Math.Min(4.0, (p.Width * (double)p.Height) / 1000000.0);
                double aspect = (p.Width >= p.Height) ? 1.08 : 1.0;
                p.QualityScore = Math.Round((p.Sharpness + 1.0) * (0.5 + mp) * aspect, 2);
                p.Ok = true;
            }
        }
        catch { }
        return p;
    }

    public static List<PhotoInfo> AnalyzeBatch(string[] paths, string[] names)
    {
        var arr = new PhotoInfo[paths.Length];
        var opts = new ParallelOptions { MaxDegreeOfParallelism = 3 };
        Parallel.For(0, paths.Length, opts, i => { arr[i] = Analyze(paths[i], names[i]); });
        return new List<PhotoInfo>(arr);
    }

    private static ImageCodecInfo GetJpgCodec()
    {
        foreach (var c in ImageCodecInfo.GetImageDecoders())
            if (c.FormatID == ImageFormat.Jpeg.Guid) return c;
        return null;
    }

    public static int[] SaveOptimizedJpg(string srcPath, string dstPath, int maxDim, long quality)
    {
        using (var fs = new FileStream(srcPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var img = Image.FromStream(fs, false, false))
        {
            ApplyExifOrientation(img);
            int w = img.Width, h = img.Height;
            double scale = 1.0;
            if (w > maxDim || h > maxDim)
                scale = Math.Min((double)maxDim / w, (double)maxDim / h);
            int nw = Math.Max(1, (int)Math.Round(w * scale));
            int nh = Math.Max(1, (int)Math.Round(h * scale));

            using (var bmp = new Bitmap(nw, nh, PixelFormat.Format24bppRgb))
            using (var g = Graphics.FromImage(bmp))
            {
                g.CompositingQuality = CompositingQuality.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.DrawImage(img, 0, 0, nw, nh);

                var codec = GetJpgCodec();
                if (codec != null)
                {
                    var ep = new EncoderParameters(1);
                    ep.Param[0] = new EncoderParameter(Encoder.Quality, quality);
                    bmp.Save(dstPath, codec, ep);
                }
                else
                {
                    bmp.Save(dstPath, ImageFormat.Jpeg);
                }
            }
            return new int[] { nw, nh };
        }
    }
}
"@

Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Drawing"

# Clean & prepare output directories
$driveAlbumsDir = Join-Path $DriveOutRoot "01-ألبومات-الأحداث-والقداسات"
$driveHistoryDir = Join-Path $DriveOutRoot "02-تاريخ-وبناء-وافتتاح-الكنيسة"
$driveBooksDir = Join-Path $DriveOutRoot "03-كتب-ومحاضرات-أبونا-كيرلس"
$driveHymnsDir = Join-Path $DriveOutRoot "04-ترانيم-وصوتيات"

New-Item -ItemType Directory -Force -Path $driveAlbumsDir, $driveHistoryDir, $driveBooksDir, $driveHymnsDir, $WebAlbumsRoot | Out-Null

$imgExts = @('.jpg', '.jpeg', '.png', '.webp', '.bmp', '.gif')

# Event definitions (exact F:\ folders, clean Arabic display titles, categories, caps)
$eventDefs = @(
    @{ src='قداس ميلاد 2018'; slug='christmas-2018'; title='قداس عيد الميلاد المجيد 2018'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=120; preSample=200 }
    @{ src='قداس عيد القيامه 2017'; slug='easter-2017'; title='قداس عيد القيامة المجيد 2017'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=150; preSample=250 }
    @{ src='قداس جمعه ختام الصوم2017'; slug='end-of-lent-2017'; title='قداس جمعة ختام الصوم 2017'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=150; preSample=250 }
    @{ src='قداس غطاس 2017'; slug='epiphany-2017'; title='قداس عيد الغطاس المجيد 2017'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=120; preSample=200 }
    @{ src='عيد الميلاد 2017'; slug='christmas-2017'; title='عيد الميلاد المجيد 2017'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=120; preSample=200 }
    @{ src='قــــــــداس عيد القيامه 2016'; slug='easter-2016'; title='قداس عيد القيامة المجيد 2016'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=100; preSample=150 }
    @{ src='قداس حد الشعانين 2016'; slug='palm-sunday-2016'; title='قداس أحد الشعانين 2016'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=80; preSample=120 }
    @{ src='القيامة 2015'; slug='easter-2015'; title='قداس عيد القيامة المجيد 2015'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=150; preSample=250 }
    @{ src='الشعانين 2015'; slug='palm-sunday-2015'; title='قداس أحد الشعانين 2015'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=80; preSample=120 }
    @{ src='صور قداس القيامة 2014'; slug='easter-2014'; title='قداس عيد القيامة المجيد 2014'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=80; preSample=120 }
    @{ src='صور يناير 2014'; slug='january-2014'; title='قداسات وأعياد يناير 2014'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=120; preSample=200 }
    @{ src='اعياد'; slug='feasts-2006-2007'; title='أعياد الكنيسة 2006 – 2007'; cat='worship'; catLabel='العبادة والأعياد'; driveGroup='albums'; maxDrive=100; preSample=150 }
    @{ src='estilam abona arsanius 17-7'; slug='fr-arsanios-reception'; title='استلام خدمة القس أرسانيوس عزت'; cat='fathers'; catLabel='الآباء والزيارات'; driveGroup='albums'; maxDrive=100; preSample=160 }
    @{ src='للطباعة'; slug='fathers-visits-hd'; title='صور الآباء الكهنة وزيارات نيافة الأنبا'; cat='fathers'; catLabel='الآباء والزيارات'; driveGroup='albums'; maxDrive=40; preSample=60 }
    @{ src='مناسبات عامة\الانبا بطرس زيارة ك'; slug='anba-botros-visit'; title='زيارة نيافة الأنبا بطرس للكنيسة'; cat='fathers'; catLabel='الآباء والزيارات'; driveGroup='albums'; maxDrive=80; preSample=120 }
    @{ src='مناسبات عامة\حفله العيد (سيدنا)'; slug='eid-celebration'; title='حفل العيد بالكنيسة'; cat='sunday'; catLabel='مدارس الأحد'; driveGroup='albums'; maxDrive=100; preSample=150 }
    @{ src='carnaval ebtida2i'; slug='primary-carnival'; title='كرنفال مرحلة ابتدائي'; cat='sunday'; catLabel='مدارس الأحد'; driveGroup='albums'; maxDrive=150; preSample=220 }
    @{ src='رحلات ومؤتمرات'; slug='trips-conferences'; title='رحلات ومؤتمرات الكنيسة'; cat='youth'; catLabel='الشباب والرحلات'; driveGroup='albums'; maxDrive=180; preSample=260; skipSub='مؤتمر الحزب الوطنى' }
    @{ src='صور علاقات عامة'; slug='public-relations'; title='الزيارات والعلاقات العامة'; cat='fathers'; catLabel='الآباء والزيارات'; driveGroup='albums'; maxDrive=50; preSample=90 }
    @{ src='Saved Pictures'; slug='church-highlights'; title='مختارات من المسرح والقداسات والخدمة'; cat='teams'; catLabel='الفرق والأنشطة'; driveGroup='albums'; maxDrive=80; preSample=120 }
    @{ src='صور افتتاح الكنيسة'; slug='church-opening-2007'; title='افتتاح الكنيسة ديسمبر 2007'; cat='history'; catLabel='تاريخ وبناء الكنيسة'; driveGroup='history'; maxDrive=120; preSample=180 }
    @{ src='صور مراحل المبانى كل الصور'; slug='building-stages-2007'; title='مراحل بناء الكنيسة 2007'; cat='history'; catLabel='تاريخ وبناء الكنيسة'; driveGroup='history'; maxDrive=120; preSample=180 }
)

$globalFingerprints = New-Object 'System.Collections.Generic.HashSet[string]'
$manifestEvents = New-Object System.Collections.Generic.List[object]
$totalDrivePhotos = 0
$totalDriveBytes = 0
$totalWebHighlights = 0

foreach ($ev in $eventDefs) {
    $srcDir = Join-Path $MediaRoot $ev.src
    if (-not (Test-Path -LiteralPath $srcDir)) {
        Write-Warning ("Skipping missing folder: " + $srcDir)
        continue
    }

    $rawFiles = Get-ChildItem -LiteralPath $srcDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
        if ($imgExts -notcontains $_.Extension.ToLower()) { return $false }
        if ($ev.skipSub -and $_.FullName.ToLower().Contains($ev.skipSub.ToLower())) { return $false }
        return $true
    } | Sort-Object FullName

    if ($rawFiles.Count -eq 0) { continue }

    # Even pre-sample if larger than preSample
    $cands = New-Object System.Collections.Generic.List[object]
    if ($rawFiles.Count -le $ev.preSample) {
        foreach ($x in $rawFiles) { $cands.Add($x) }
    } else {
        $step = $rawFiles.Count / [double]$ev.preSample
        for ($i = 0; $i -lt $ev.preSample; $i++) {
            $idx = [int][math]::Floor($i * $step)
            if ($idx -ge $rawFiles.Count) { $idx = $rawFiles.Count - 1 }
            $cands.Add($rawFiles[$idx])
        }
    }

    Write-Output ("Processing [{0}] ({1} raw -> {2} candidates)..." -f $ev.title, $rawFiles.Count, $cands.Count)
    $pArr = [string[]]($cands | ForEach-Object { $_.FullName })
    $nArr = [string[]]($cands | ForEach-Object { $_.Name })
    $analyzed = [AlbumProcessor]::AnalyzeBatch($pArr, $nArr) | Where-Object { $_.Ok }

    # Exact fingerprint dedup (global)
    $uniqueExact = New-Object System.Collections.Generic.List[object]
    $exactDup = 0
    foreach ($a in $analyzed) {
        if ($globalFingerprints.Add($a.Fingerprint)) { $uniqueExact.Add($a) } else { $exactDup++ }
    }

    # Perceptual dHash dedup within event (keep sharpest per burst!)
    $byQual = $uniqueExact | Sort-Object QualityScore -Descending
    $clusters = New-Object System.Collections.Generic.List[object]
    $nearDup = 0
    foreach ($a in $byQual) {
        $dup = $false
        foreach ($rep in $clusters) {
            if ([AlbumProcessor]::Hamming($a.DHash, $rep.DHash) -le $HammingThreshold) {
                $dup = $true; $nearDup++; break
            }
        }
        if (-not $dup) { $clusters.Add($a) }
    }

    # Order chronologically by name and cap at maxDrive
    $ordered = $clusters | Sort-Object Name
    $driveKeep = New-Object System.Collections.Generic.List[object]
    if ($ordered.Count -le $ev.maxDrive) {
        foreach ($x in $ordered) { $driveKeep.Add($x) }
    } else {
        $step = $ordered.Count / [double]$ev.maxDrive
        for ($i = 0; $i -lt $ev.maxDrive; $i++) {
            $idx = [int][math]::Floor($i * $step)
            if ($idx -ge $ordered.Count) { $idx = $ordered.Count - 1 }
            $driveKeep.Add($ordered[$idx])
        }
    }

    # Export Drive folder (max 1600px, quality 84, EXIF-corrected)
    $baseDriveDir = if ($ev.driveGroup -eq 'history') { $driveHistoryDir } else { $driveAlbumsDir }
    $evDriveDir = Join-Path $baseDriveDir $ev.title
    if (Test-Path -LiteralPath $evDriveDir) { Remove-Item -LiteralPath $evDriveDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $evDriveDir | Out-Null

    $evBytes = 0
    $k = 0
    foreach ($item in $driveKeep) {
        $k++
        $dst = Join-Path $evDriveDir ("{0}-{1:D3}.jpg" -f $ev.slug, $k)
        [void][AlbumProcessor]::SaveOptimizedJpg($item.FullPath, $dst, $DriveMaxDim, 84L)
        $evBytes += (Get-Item -LiteralPath $dst).Length
    }
    $totalDrivePhotos += $driveKeep.Count
    $totalDriveBytes += $evBytes

    # Pick top $WebHighlightsPerEvent evenly spaced for the website gallery album
    $webPick = New-Object System.Collections.Generic.List[object]
    if ($driveKeep.Count -le $WebHighlightsPerEvent) {
        foreach ($x in $driveKeep) { $webPick.Add($x) }
    } else {
        $bucket = $driveKeep.Count / [double]$WebHighlightsPerEvent
        for ($b = 0; $b -lt $WebHighlightsPerEvent; $b++) {
            $s = [int][math]::Floor($b * $bucket)
            $e = [int][math]::Floor(($b + 1) * $bucket) - 1
            if ($e -lt $s) { $e = $s }
            if ($e -ge $driveKeep.Count) { $e = $driveKeep.Count - 1 }
            $best = $null
            for ($m = $s; $m -le $e; $m++) {
                if ($null -eq $best -or $driveKeep[$m].QualityScore -gt $best.QualityScore) { $best = $driveKeep[$m] }
            }
            if ($null -ne $best) { $webPick.Add($best) }
        }
    }

    $evWebDir = Join-Path $WebAlbumsRoot $ev.slug
    if (Test-Path -LiteralPath $evWebDir) { Remove-Item -LiteralPath $evWebDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $evWebDir | Out-Null

    $webPhotosMeta = New-Object System.Collections.Generic.List[object]
    $wIdx = 0
    foreach ($item in $webPick) {
        $wIdx++
        $fn = ("{0}-{1:D2}.jpg" -f $ev.slug, $wIdx)
        $dst = Join-Path $evWebDir $fn
        $dims = [AlbumProcessor]::SaveOptimizedJpg($item.FullPath, $dst, $WebMaxDim, 80L)
        $webPhotosMeta.Add([PSCustomObject]@{
            webPath = "media/albums/$($ev.slug)/$fn"
            designPath = "../media/albums/$($ev.slug)/$fn"
            width = $dims[0]
            height = $dims[1]
            caption = "$($ev.title) ($wIdx)"
        })
    }
    $totalWebHighlights += $webPhotosMeta.Count

    $manifestEvents.Add([PSCustomObject]@{
        slug = $ev.slug
        title = $ev.title
        category = $ev.cat
        categoryLabel = $ev.catLabel
        rawCount = $rawFiles.Count
        exactDuplicatesRemoved = $exactDup
        nearDuplicatesRemoved = $nearDup
        driveCount = $driveKeep.Count
        driveMB = [math]::Round($evBytes / 1MB, 2)
        driveFolderName = $ev.title
        driveUrl = ""
        webHighlights = $webPhotosMeta
    })

    Write-Output ("  -> Drive: {0} unique photos ({1:N1} MB) | Removed dup:{2} nearDup:{3} | Web highlights: {4}" -f $driveKeep.Count, ($evBytes / 1MB), $exactDup, $nearDup, $webPhotosMeta.Count)
}

# Copy Books (كتب ابونا كيرلس)
$booksSrc = Join-Path $MediaRoot "كتب ابونا كيرلس"
$booksCount = 0
$booksMB = 0
if (Test-Path -LiteralPath $booksSrc) {
    Write-Output "Copying Books (كتب ابونا كيرلس)..."
    $bookFiles = Get-ChildItem -LiteralPath $booksSrc -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Extension.ToLower() -ne '.lnk' }
    foreach ($bf in $bookFiles) {
        $rel = $bf.FullName.Substring($booksSrc.Length).TrimStart('\')
        $dst = Join-Path $driveBooksDir $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
        Copy-Item -LiteralPath $bf.FullName -Destination $dst -Force
        $booksCount++
        $booksMB += $bf.Length
    }
    $booksMB = [math]::Round($booksMB / 1MB, 2)
    Write-Output ("  -> Copied {0} book/lecture files ({1} MB)" -f $booksCount, $booksMB)
}

# Copy Hymns (ترانيم + مناسبات audio)
$hymnsCount = 0
$hymnsMB = 0
foreach ($hs in @('ترانيم', 'مناسبات')) {
    $hSrc = Join-Path $MediaRoot $hs
    if (Test-Path -LiteralPath $hSrc) {
        $hFiles = Get-ChildItem -LiteralPath $hSrc -File -Recurse -ErrorAction SilentlyContinue | Where-Object { @('.mp3','.wav','.m4a') -contains $_.Extension.ToLower() }
        foreach ($hf in $hFiles) {
            $dst = Join-Path $driveHymnsDir $hf.Name
            Copy-Item -LiteralPath $hf.FullName -Destination $dst -Force
            $hymnsCount++
            $hymnsMB += $hf.Length
        }
    }
}
$hymnsMB = [math]::Round($hymnsMB / 1MB, 2)
Write-Output ("  -> Copied {0} audio/hymn files ({1} MB)" -f $hymnsCount, $hymnsMB)

$outObj = [PSCustomObject]@{
    generatedAt = (Get-Date).ToString("o")
    drivePackagePath = $DriveOutRoot
    summary = [PSCustomObject]@{
        eventsCount = $manifestEvents.Count
        totalDrivePhotos = $totalDrivePhotos
        totalDrivePhotosMB = [math]::Round($totalDriveBytes / 1MB, 2)
        totalWebHighlights = $totalWebHighlights
        booksFiles = $booksCount
        booksMB = $booksMB
        hymnsFiles = $hymnsCount
        hymnsMB = $hymnsMB
    }
    events = $manifestEvents
}

$json = $outObj | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($ManifestOut, $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Output "=== ALL DONE ==="
$outObj.summary | Format-List

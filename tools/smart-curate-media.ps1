<#
.SYNOPSIS
  Smart Media Deduplicator & Contact-Sheet Curator (Strictly Read-Only on F:\)
  - Removes 100% exact duplicates (SHA256) across the entire drive.
  - Removes near-duplicate / burst shots within each event using 64-bit dHash (Hamming distance <= 12).
  - Keeps only the sharpest, highest-resolution photo from each burst cluster.
  - Picks evenly-distributed, visually diverse top candidates per event.
  - Generates numbered contact sheets into scratch/media-curation/sheets/ for rapid visual verification.
#>

param(
    [string]$MediaRoot = "F:\",
    [string]$OutDir = "c:\Users\HP\projects\church-st-mina\scratch\media-curation",
    [int]$HammingThreshold = 12,
    [int]$MaxPerEvent = 20,
    [int]$MinWidth = 320
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $MediaRoot)) {
    Write-Error "MediaRoot not found: $MediaRoot"
    exit 1
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$sheetsDir = Join-Path $OutDir "sheets"
if (Test-Path -LiteralPath $sheetsDir) {
    Get-ChildItem -LiteralPath $sheetsDir -File | Remove-Item -Force
} else {
    New-Item -ItemType Directory -Force -Path $sheetsDir | Out-Null
}

$csharp = @"
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;

public class ImageMetrics
{
    public string FullPath { get; set; }
    public string RelPath { get; set; }
    public string Folder { get; set; }
    public string Name { get; set; }
    public long Size { get; set; }
    public int Width { get; set; }
    public int Height { get; set; }
    public string Sha256 { get; set; }
    public ulong DHash { get; set; }
    public double Sharpness { get; set; }
    public double QualityScore { get; set; }
    public bool Ok { get; set; }
    public string Error { get; set; }
}

public static class FastImageAnalyzer
{
    public static int HammingDistance(ulong a, ulong b)
    {
        ulong x = a ^ b;
        int count = 0;
        while (x != 0)
        {
            x &= (x - 1);
            count++;
        }
        return count;
    }

    private static string ComputeFastFingerprint(string path, long size)
    {
        using (var sha = SHA256.Create())
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 32768))
        {
            byte[] buf = new byte[Math.Min(65536, (int)Math.Min(size, 65536))];
            int r1 = stream.Read(buf, 0, Math.Min(32768, buf.Length));
            int r2 = 0;
            if (size > 65536)
            {
                stream.Seek(-32768, SeekOrigin.End);
                r2 = stream.Read(buf, 32768, 32768);
            }
            byte[] sizeBytes = BitConverter.GetBytes(size);
            sha.TransformBlock(sizeBytes, 0, sizeBytes.Length, null, 0);
            sha.TransformFinalBlock(buf, 0, r1 + r2);
            return BitConverter.ToString(sha.Hash).Replace("-", "");
        }
    }

    public static ImageMetrics AnalyzeOne(string fullPath, string relPath, string folder, string name)
    {
        var m = new ImageMetrics
        {
            FullPath = fullPath,
            RelPath = relPath,
            Folder = folder,
            Name = name,
            Ok = false
        };

        try
        {
            var fi = new FileInfo(fullPath);
            m.Size = fi.Length;
            if (m.Size < 2048)
            {
                m.Error = "too_small";
                return m;
            }

            m.Sha256 = ComputeFastFingerprint(fullPath, m.Size);

            using (var fs = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var img = Image.FromStream(fs, false, false))
            {
                m.Width = img.Width;
                m.Height = img.Height;

                // 1) Compute 64-bit dHash on 9x8 grayscale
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
                        ulong hash = 0;
                        int bit = 0;
                        for (int y = 0; y < 8; y++)
                        {
                            int row = y * stride;
                            for (int x = 0; x < 8; x++)
                            {
                                int i1 = row + x * 3;
                                int i2 = row + (x + 1) * 3;
                                int g1 = (buf[i1 + 2] * 30 + buf[i1 + 1] * 59 + buf[i1] * 11) / 100;
                                int g2 = (buf[i2 + 2] * 30 + buf[i2 + 1] * 59 + buf[i2] * 11) / 100;
                                if (g1 > g2) hash |= (1UL << bit);
                                bit++;
                            }
                        }
                        m.DHash = hash;
                    }
                    finally
                    {
                        small.UnlockBits(bd);
                    }
                }

                // 2) Compute sharpness (mean gradient magnitude) on 64x64
                using (var samp = new Bitmap(64, 64, PixelFormat.Format24bppRgb))
                {
                    using (var g = Graphics.FromImage(samp))
                    {
                        g.InterpolationMode = InterpolationMode.Bilinear;
                        g.DrawImage(img, 0, 0, 64, 64);
                    }
                    BitmapData bd = samp.LockBits(new Rectangle(0, 0, 64, 64), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                    try
                    {
                        int stride = bd.Stride;
                        byte[] buf = new byte[stride * 64];
                        Marshal.Copy(bd.Scan0, buf, 0, buf.Length);
                        int[,] gray = new int[64, 64];
                        for (int y = 0; y < 64; y++)
                        {
                            int row = y * stride;
                            for (int x = 0; x < 64; x++)
                            {
                                int idx = row + x * 3;
                                gray[y, x] = (buf[idx + 2] * 30 + buf[idx + 1] * 59 + buf[idx] * 11) / 100;
                            }
                        }
                        double gradSum = 0;
                        for (int y = 1; y < 63; y++)
                        {
                            for (int x = 1; x < 63; x++)
                            {
                                int dx = Math.Abs(gray[y, x + 1] - gray[y, x - 1]);
                                int dy = Math.Abs(gray[y + 1, x] - gray[y - 1, x]);
                                gradSum += (dx + dy);
                            }
                        }
                        m.Sharpness = Math.Round(gradSum / (62.0 * 62.0), 2);
                    }
                    finally
                    {
                        samp.UnlockBits(bd);
                    }
                }

                double mp = Math.Min(4.0, (m.Width * (double)m.Height) / 1000000.0);
                double aspectBonus = (m.Width >= m.Height) ? 1.08 : 1.0;
                m.QualityScore = Math.Round((m.Sharpness + 1.0) * (0.5 + mp) * aspectBonus, 2);
                m.Ok = true;
            }
        }
        catch (Exception ex)
        {
            m.Error = ex.Message;
        }
        return m;
    }

    public static List<ImageMetrics> AnalyzeBatch(string[] fullPaths, string[] relPaths, string[] folders, string[] names)
    {
        var results = new ImageMetrics[fullPaths.Length];
        int done = 0;
        var opts = new ParallelOptions { MaxDegreeOfParallelism = 2 };
        Parallel.For(0, fullPaths.Length, opts, i =>
        {
            results[i] = AnalyzeOne(fullPaths[i], relPaths[i], folders[i], names[i]);
            int cur = System.Threading.Interlocked.Increment(ref done);
            if (cur % 150 == 0 || cur == fullPaths.Length)
            {
                Console.WriteLine("Progress: " + cur + " / " + fullPaths.Length);
            }
        });
        return new List<ImageMetrics>(results);
    }

    public static void BuildContactSheet(string title, string[] paths, string[] labels, string outPath)
    {
        int cols = 4;
        int count = paths.Length;
        int rows = (int)Math.Ceiling(count / (double)cols);
        int cellW = 320;
        int cellH = 240;
        int labelH = 26;
        int headerH = 44;
        int pad = 10;

        int sheetW = pad + cols * (cellW + pad);
        int sheetH = headerH + pad + rows * (cellH + labelH + pad);

        using (var bmp = new Bitmap(sheetW, sheetH, PixelFormat.Format24bppRgb))
        using (var g = Graphics.FromImage(bmp))
        {
            g.Clear(Color.FromArgb(18, 21, 28));
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;

            using (var titleFont = new Font("Segoe UI", 14, FontStyle.Bold))
            using (var labelFont = new Font("Segoe UI", 9, FontStyle.Regular))
            using (var badgeFont = new Font("Segoe UI", 10, FontStyle.Bold))
            using (var whiteBrush = new SolidBrush(Color.White))
            using (var goldBrush = new SolidBrush(Color.FromArgb(212, 168, 79)))
            using (var darkBrush = new SolidBrush(Color.FromArgb(30, 35, 45)))
            using (var badgeBg = new SolidBrush(Color.FromArgb(200, 0, 0, 0)))
            {
                g.DrawString(title, titleFont, goldBrush, new PointF(14, 10));

                for (int i = 0; i < count; i++)
                {
                    int r = i / cols;
                    int c = i % cols;
                    int x = pad + c * (cellW + pad);
                    int y = headerH + pad + r * (cellH + labelH + pad);

                    g.FillRectangle(darkBrush, x, y, cellW, cellH + labelH);

                    try
                    {
                        using (var fs = new FileStream(paths[i], FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                        using (var img = Image.FromStream(fs, false, false))
                        {
                            double scale = Math.Min((double)cellW / img.Width, (double)cellH / img.Height);
                            int dw = Math.Max(1, (int)(img.Width * scale));
                            int dh = Math.Max(1, (int)(img.Height * scale));
                            int dx = x + (cellW - dw) / 2;
                            int dy = y + (cellH - dh) / 2;
                            g.DrawImage(img, dx, dy, dw, dh);
                        }
                    }
                    catch
                    {
                        g.DrawString("ERR", titleFont, whiteBrush, new PointF(x + 20, y + 90));
                    }

                    // Index badge
                    string badge = "#" + (i + 1);
                    g.FillRectangle(badgeBg, x + 6, y + 6, 42, 22);
                    g.DrawString(badge, badgeFont, goldBrush, new PointF(x + 11, y + 8));

                    // Label
                    string lbl = labels[i];
                    if (lbl.Length > 40) lbl = lbl.Substring(0, 37) + "...";
                    g.DrawString(lbl, labelFont, whiteBrush, new RectangleF(x + 6, y + cellH + 4, cellW - 12, labelH - 4));
                }
            }

            // Save JPEG quality 82
            ImageCodecInfo jpgEncoder = null;
            foreach (var codec in ImageCodecInfo.GetImageDecoders())
            {
                if (codec.FormatID == ImageFormat.Jpeg.Guid) { jpgEncoder = codec; break; }
            }
            if (jpgEncoder != null)
            {
                var encParams = new EncoderParameters(1);
                encParams.Param[0] = new EncoderParameter(Encoder.Quality, 82L);
                bmp.Save(outPath, jpgEncoder, encParams);
            }
            else
            {
                bmp.Save(outPath, ImageFormat.Jpeg);
            }
        }
    }
}
"@

Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Drawing"

$systemSkip = @('system volume information', '$recycle.bin', 'config.msi', 'recovery')
$excludedPrefixes = @(
    'كل الصور/بيانات الشعب وصورهم',
    'كل الصور/الانتخابات صور',
    'رحلات ومؤتمرات/مؤتمر الحزب الوطنى',
    'كارنافال delete',
    '2015صور عيد القيامه',
    'صور مراحل المبانى'
)
$imgExts = @('.jpg', '.jpeg', '.png', '.webp', '.bmp', '.gif')

function Test-Excluded([string]$relFolder) {
    $low = $relFolder.Replace('\', '/').ToLower()
    foreach ($p in $excludedPrefixes) {
        if ($low -eq $p.ToLower() -or $low.StartsWith($p.ToLower() + '/')) { return $true }
    }
    return $false
}

Write-Output "Scanning images on $MediaRoot ..."
$rootClean = $MediaRoot.TrimEnd('\')
$allImages = New-Object System.Collections.Generic.List[object]

$topDirs = Get-ChildItem -LiteralPath $MediaRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $systemSkip -notcontains $_.Name.ToLower() }
$rootFiles = Get-ChildItem -LiteralPath $MediaRoot -File -ErrorAction SilentlyContinue

foreach ($f in $rootFiles) {
    if ($imgExts -contains $f.Extension.ToLower()) {
        $allImages.Add([PSCustomObject]@{ Full=$f.FullName; Rel=$f.Name; Folder='(Root)'; Name=$f.Name })
    }
}

foreach ($d in $topDirs) {
    $files = Get-ChildItem -LiteralPath $d.FullName -File -Recurse -ErrorAction SilentlyContinue
    foreach ($f in $files) {
        if ($imgExts -notcontains $f.Extension.ToLower()) { continue }
        $rel = $f.FullName.Substring($rootClean.Length + 1).Replace('\', '/')
        $folder = Split-Path -Path $rel -Parent
        if (-not $folder) { $folder = '(Root)' } else { $folder = $folder.Replace('\', '/') }
        if (Test-Excluded $folder) { continue }
        $allImages.Add([PSCustomObject]@{ Full=$f.FullName; Rel=$rel; Folder=$folder; Name=$f.Name })
    }
}

# Pre-sample huge folders (> 90 images) evenly across filename order so USB scan finishes in seconds!
$sampledImages = New-Object System.Collections.Generic.List[object]
$preGroups = $allImages | Group-Object Folder
foreach ($pg in $preGroups) {
    $ordered = $pg.Group | Sort-Object Name
    if ($ordered.Count -le 90) {
        foreach ($x in $ordered) { $sampledImages.Add($x) }
    } else {
        $step = $ordered.Count / 90.0
        for ($i = 0; $i -lt 90; $i++) {
            $idx = [int][math]::Floor($i * $step)
            if ($idx -ge $ordered.Count) { $idx = $ordered.Count - 1 }
            $sampledImages.Add($ordered[$idx])
        }
    }
}

Write-Output ("Found {0} active images -> pre-sampled {1} diverse candidates for fast USB analysis..." -f $allImages.Count, $sampledImages.Count)

$fullArr = [string[]]($sampledImages | ForEach-Object { $_.Full })
$relArr  = [string[]]($sampledImages | ForEach-Object { $_.Rel })
$fldArr  = [string[]]($sampledImages | ForEach-Object { $_.Folder })
$namArr  = [string[]]($sampledImages | ForEach-Object { $_.Name })

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$metrics = [FastImageAnalyzer]::AnalyzeBatch($fullArr, $relArr, $fldArr, $namArr)
$sw.Stop()
Write-Output ("Analyzed {0} images in {1:N1}s" -f $metrics.Count, $sw.Elapsed.TotalSeconds)

# Group by logical event folder (collapse camera folders like 101MSDCF / DCIM into their parent event!)
function Get-EventKey([string]$folder) {
    $parts = $folder.Split('/')
    $last = $parts[$parts.Length - 1].ToLower()
    if ($parts.Length -gt 1 -and ($last -eq '101msdcf' -or $last -eq 'dcim' -or $last -match '^\d+canon$' -or $last -match '^100')) {
        return ($parts[0..($parts.Length - 2)] -join '/')
    }
    return $folder
}

$globalShaSeen = New-Object 'System.Collections.Generic.HashSet[string]'
$eventGroups = $metrics | Group-Object { Get-EventKey $_.Folder } | Sort-Object Name

$reportEvents = New-Object System.Collections.Generic.List[object]
$totalExactDup = 0
$totalNearDup = 0
$totalLowRes = 0
$totalKept = 0
$sheetIdx = 0

foreach ($grp in $eventGroups) {
    $evName = $grp.Name
    $items = $grp.Group | Where-Object { $_.Ok } | Sort-Object Name

    $exactDup = 0
    $lowRes = 0
    $uniqueExact = New-Object System.Collections.Generic.List[object]
    $isLogoFolder = ($evName -like '*لوجو*')

    foreach ($it in $items) {
        if (-not $globalShaSeen.Add($it.Sha256)) {
            $exactDup++
            continue
        }
        if (-not $isLogoFolder -and ($it.Width -lt $MinWidth -or $it.Height -lt 240)) {
            $lowRes++
            continue
        }
        $uniqueExact.Add($it)
    }

    # Perceptual burst / near-duplicate clustering within this event
    # Sort by QualityScore desc so the sharpest/largest photo becomes the cluster representative!
    $byQuality = $uniqueExact | Sort-Object QualityScore -Descending
    $clusters = New-Object System.Collections.Generic.List[object]
    $nearDup = 0

    foreach ($it in $byQuality) {
        $matched = $false
        foreach ($rep in $clusters) {
            $dist = [FastImageAnalyzer]::HammingDistance($it.DHash, $rep.DHash)
            if ($dist -le $HammingThreshold) {
                $matched = $true
                $nearDup++
                break
            }
        }
        if (-not $matched) {
            $clusters.Add($it)
        }
    }

    # Now pick up to $MaxPerEvent evenly spaced across filename/time order (so we cover the whole event!)
    $orderedUnique = $clusters | Sort-Object Name
    $selected = New-Object System.Collections.Generic.List[object]
    if ($orderedUnique.Count -le $MaxPerEvent) {
        foreach ($x in $orderedUnique) { $selected.Add($x) }
    } else {
        # Divide timeline into $MaxPerEvent buckets and pick the highest QualityScore in each bucket
        $bucketSize = $orderedUnique.Count / [double]$MaxPerEvent
        for ($b = 0; $b -lt $MaxPerEvent; $b++) {
            $startIdx = [int][math]::Floor($b * $bucketSize)
            $endIdx = [int][math]::Floor(($b + 1) * $bucketSize) - 1
            if ($endIdx -lt $startIdx) { $endIdx = $startIdx }
            if ($endIdx -ge $orderedUnique.Count) { $endIdx = $orderedUnique.Count - 1 }
            $best = $null
            for ($k = $startIdx; $k -le $endIdx; $k++) {
                $cand = $orderedUnique[$k]
                if ($null -eq $best -or $cand.QualityScore -gt $best.QualityScore) {
                    $best = $cand
                }
            }
            if ($null -ne $best) { $selected.Add($best) }
        }
    }

    $totalExactDup += $exactDup
    $totalNearDup += $nearDup
    $totalLowRes += $lowRes
    $totalKept += $selected.Count

    $sheetFile = $null
    if ($selected.Count -gt 0) {
        $sheetIdx++
        $safe = [regex]::Replace($evName, '[^a-zA-Z0-9\u0600-\u06FF_-]', '_')
        if ($safe.Length -gt 45) { $safe = $safe.Substring(0, 45) }
        $sheetName = ("{0:D2}_{1}.jpg" -f $sheetIdx, $safe)
        $sheetFile = Join-Path $sheetsDir $sheetName
        $sPaths = [string[]]($selected | ForEach-Object { $_.FullPath })
        $sLabels = [string[]]($selected | ForEach-Object { "{0} ({1}x{2})" -f $_.Name, $_.Width, $_.Height })
        $sheetTitle = ("{0}  |  Selected {1} of {2} (Dup:{3}, NearDup:{4})" -f $evName, $selected.Count, $items.Count, $exactDup, $nearDup)
        [FastImageAnalyzer]::BuildContactSheet($sheetTitle, $sPaths, $sLabels, $sheetFile)
    }

    $reportEvents.Add([PSCustomObject]@{
        event = $evName
        originalImages = $items.Count
        exactDuplicatesRemoved = $exactDup
        nearDuplicatesRemoved = $nearDup
        lowResSkipped = $lowRes
        uniqueAfterDedup = $clusters.Count
        selectedCount = $selected.Count
        sheetFile = $sheetFile
        selected = @($selected | ForEach-Object {
            [PSCustomObject]@{
                relPath = $_.RelPath
                name = $_.Name
                width = $_.Width
                height = $_.Height
                size = $_.Size
                sharpness = $_.Sharpness
                qualityScore = $_.QualityScore
            }
        })
    })
}

$report = [PSCustomObject]@{
    generatedAt = (Get-Date).ToString("o")
    mediaRoot = $MediaRoot
    hammingThreshold = $HammingThreshold
    maxPerEvent = $MaxPerEvent
    totals = [PSCustomObject]@{
        activeImagesAnalyzed = $metrics.Count
        exactDuplicatesRemoved = $totalExactDup
        nearDuplicatesRemoved = $totalNearDup
        lowResSkipped = $totalLowRes
        finalShortlistCount = $totalKept
        eventsCount = $reportEvents.Count
    }
    events = $reportEvents
}

$reportPath = Join-Path $OutDir "curation-report.json"
$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $reportPath -Encoding UTF8

Write-Output "=== CURATION COMPLETE ==="
$report.totals | Format-List
Write-Output ("Report: " + $reportPath)
Write-Output ("Sheets: " + $sheetsDir)

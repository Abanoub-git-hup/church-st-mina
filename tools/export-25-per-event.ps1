<#
.SYNOPSIS
  Fast SSD export: picks up to 25 evenly distributed photos (start, middle, end)
  from each of the 22 clean Drive-ready event folders, optimizes to 1080px JPEG Q78
  into media/albums/<slug>/, and updates data/albums-manifest.json.
#>
param(
    [int]$PerEvent = 25,
    [int]$MaxDim = 1080,
    [long]$Quality = 78
)

$ErrorActionPreference = "Stop"

$csharp = @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

public static class FastResizer
{
    private static ImageCodecInfo _jpg;
    private static ImageCodecInfo GetJpg()
    {
        if (_jpg != null) return _jpg;
        foreach (var c in ImageCodecInfo.GetImageDecoders())
            if (c.FormatID == ImageFormat.Jpeg.Guid) { _jpg = c; break; }
        return _jpg;
    }

    public static int[] ResizeJpg(string src, string dst, int maxDim, long q)
    {
        using (var fs = new FileStream(src, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var img = Image.FromStream(fs, false, false))
        {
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
                var codec = GetJpg();
                var ep = new EncoderParameters(1);
                ep.Param[0] = new EncoderParameter(Encoder.Quality, q);
                bmp.Save(dst, codec, ep);
            }
            return new int[] { nw, nh };
        }
    }
}
"@
Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Drawing"

$mPath = "C:\Users\HP\projects\church-st-mina\data\albums-manifest.json"
$webRoot = "C:\Users\HP\projects\church-st-mina\media\albums"
$driveAlbums = "C:\Users\HP\projects\church-st-mina-drive-ready\01-ألبومات-الأحداث-والقداسات"
$driveHistory = "C:\Users\HP\projects\church-st-mina-drive-ready\02-تاريخ-وبناء-وافتتاح-الكنيسة"

$manifest = Get-Content -LiteralPath $mPath -Raw -Encoding UTF8 | ConvertFrom-Json
$totalPhotos = 0
$totalBytes = 0

foreach ($ev in $manifest.events) {
    $srcDir = Join-Path $driveAlbums $ev.driveFolderName
    if (-not (Test-Path -LiteralPath $srcDir)) {
        $srcDir = Join-Path $driveHistory $ev.driveFolderName
    }
    if (-not (Test-Path -LiteralPath $srcDir)) {
        Write-Warning ("Folder not found for: " + $ev.title)
        continue
    }

    $files = Get-ChildItem -LiteralPath $srcDir -Filter "*.jpg" | Sort-Object Name
    $count = $files.Count
    if ($count -eq 0) { continue }

    $outDir = Join-Path $webRoot $ev.slug
    if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    $take = [math]::Min($PerEvent, $count)
    $meta = New-Object System.Collections.Generic.List[object]

    for ($k = 0; $k -lt $take; $k++) {
        # Evenly distributed from first photo (index 0) through middle to last photo (index count-1)
        if ($take -eq 1) {
            $idx = 0
        } else {
            $idx = [int][math]::Round($k * ($count - 1) / [double]($take - 1))
        }
        $src = $files[$idx].FullName
        $fn = ("{0}-{1:D2}.jpg" -f $ev.slug, ($k + 1))
        $dst = Join-Path $outDir $fn
        $dims = [FastResizer]::ResizeJpg($src, $dst, $MaxDim, $Quality)
        $totalBytes += (Get-Item -LiteralPath $dst).Length
        $meta.Add([PSCustomObject]@{
            webPath = "media/albums/$($ev.slug)/$fn"
            designPath = "../media/albums/$($ev.slug)/$fn"
            width = $dims[0]
            height = $dims[1]
            caption = "$($ev.title) ($($k + 1))"
        })
    }

    $ev.webHighlights = $meta
    $totalPhotos += $meta.Count
}

$manifest.summary.totalWebHighlights = $totalPhotos
$json = $manifest | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($mPath, $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Output ("Exported {0} evenly distributed web photos across {1} events | Total size: {2:N1} MB" -f $totalPhotos, $manifest.events.Count, ($totalBytes / 1MB))

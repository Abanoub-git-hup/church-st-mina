<#
.SYNOPSIS
  Exports and optimizes the 48 approved photos from F:\ (read-only) into media/curated/
  Max dimension 1280px, JPEG quality 82 (or PNG for brand logos), writes data/curated-manifest.json.
#>
$ErrorActionPreference = "Stop"

$selPath = "c:\Users\HP\projects\church-st-mina\data\media-selection.json"
$outBase = "c:\Users\HP\projects\church-st-mina\media\curated"
$manifestPath = "c:\Users\HP\projects\church-st-mina\data\curated-manifest.json"
$mediaRoot = "F:\"

$csharp = @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

public static class MediaOptimizer
{
    public static int[] OptimizeImage(string srcPath, string dstPath, int maxDim, long jpegQuality, bool keepPng)
    {
        using (var fs = new FileStream(srcPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var img = Image.FromStream(fs, false, false))
        {
            int w = img.Width;
            int h = img.Height;
            double scale = 1.0;
            if (w > maxDim || h > maxDim)
            {
                scale = Math.Min((double)maxDim / w, (double)maxDim / h);
            }
            int nw = Math.Max(1, (int)Math.Round(w * scale));
            int nh = Math.Max(1, (int)Math.Round(h * scale));

            var pf = keepPng ? PixelFormat.Format32bppArgb : PixelFormat.Format24bppRgb;
            using (var bmp = new Bitmap(nw, nh, pf))
            using (var g = Graphics.FromImage(bmp))
            {
                g.CompositingQuality = CompositingQuality.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = SmoothingMode.HighQuality;
                if (keepPng) g.Clear(Color.Transparent);
                g.DrawImage(img, 0, 0, nw, nh);

                if (keepPng)
                {
                    bmp.Save(dstPath, ImageFormat.Png);
                }
                else
                {
                    ImageCodecInfo jpg = null;
                    foreach (var c in ImageCodecInfo.GetImageDecoders())
                    {
                        if (c.FormatID == ImageFormat.Jpeg.Guid) { jpg = c; break; }
                    }
                    if (jpg != null)
                    {
                        var ep = new EncoderParameters(1);
                        ep.Param[0] = new EncoderParameter(Encoder.Quality, jpegQuality);
                        bmp.Save(dstPath, jpg, ep);
                    }
                    else
                    {
                        bmp.Save(dstPath, ImageFormat.Jpeg);
                    }
                }
            }
            return new int[] { nw, nh };
        }
    }
}
"@
Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Drawing"

$sel = Get-Content -LiteralPath $selPath -Raw -Encoding UTF8 | ConvertFrom-Json
if (Test-Path -LiteralPath $outBase) { Remove-Item -LiteralPath $outBase -Recurse -Force }
New-Item -ItemType Directory -Force -Path $outBase | Out-Null

$counters = @{}
$manifest = New-Object System.Collections.Generic.List[object]
$totalBytes = 0

foreach ($prop in $sel.items.PSObject.Properties) {
    $rel = $prop.Name
    $meta = $prop.Value
    if ($meta.decision -ne 'website') { continue }

    $srcFull = Join-Path $mediaRoot ($rel.Replace('/', '\'))
    if (-not (Test-Path -LiteralPath $srcFull)) {
        Write-Warning "Source missing: $srcFull"
        continue
    }

    $target = $meta.target
    $parts = $target.Split(':')
    $group = $parts[0] # service, priest, church, album
    $slug = if ($parts.Length -gt 1) { $parts[1] } else { 'general' }
    $subDir = Join-Path $outBase $group
    New-Item -ItemType Directory -Force -Path $subDir | Out-Null

    $key = "$group-$slug"
    $counters[$key] = ($counters[$key] + 1)
    $idx = $counters[$key]

    $isPng = ($target -eq 'church:brand-logo' -and [System.IO.Path]::GetExtension($srcFull).ToLower() -eq '.png')
    $ext = if ($isPng) { '.png' } else { '.jpg' }
    $fileName = ("{0}-{1:D2}{2}" -f $slug, $idx, $ext)
    $dstFull = Join-Path $subDir $fileName
    $webRel = "media/curated/$group/$fileName"

    $dims = [MediaOptimizer]::OptimizeImage($srcFull, $dstFull, 1280, 82L, $isPng)
    $fi = Get-Item -LiteralPath $dstFull
    $totalBytes += $fi.Length

    $manifest.Add([PSCustomObject]@{
        target = $target
        group = $group
        slug = $slug
        webPath = $webRel
        designPath = "../$webRel"
        width = $dims[0]
        height = $dims[1]
        bytes = $fi.Length
        caption = $meta.note
        sourceRel = $rel
    })
}

$json = $manifest | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($manifestPath, $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Output ("Exported {0} optimized images | Total size: {1:N2} MB" -f $manifest.Count, ($totalBytes / 1MB))

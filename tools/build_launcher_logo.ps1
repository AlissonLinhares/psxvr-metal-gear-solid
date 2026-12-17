<#
.SYNOPSIS
Draws the launcher logo, "PSX VR: Metal Gear Solid" (assets/branding/psx-vr-logo.png).

An original text logo: a Windows system font, our own layout, colours and headset drawing.
It does not use or imitate the official Metal Gear Solid logo. Run it again after a change.
#>
[CmdletBinding()]
param([string]$Output)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not $Output) { $Output = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets/branding/psx-vr-logo.png' }

$mint = [Drawing.Color]::FromArgb(96, 224, 176)
$white = [Drawing.Color]::FromArgb(240, 244, 242)
$dark = [Drawing.Color]::FromArgb(25, 28, 30)

function New-RoundedPath([float]$x, [float]$y, [float]$width, [float]$height, [float]$radius) {
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $size = 2 * $radius
    $path.AddArc($x, $y, $size, $size, 180, 90)
    $path.AddArc($x + $width - $size, $y, $size, $size, 270, 90)
    $path.AddArc($x + $width - $size, $y + $height - $size, $size, $size, 0, 90)
    $path.AddArc($x, $y + $height - $size, $size, $size, 90, 90)
    $path.CloseFigure()
    return $path
}

# Twice the banner size (688x106), so it stays sharp on high-DPI screens.
$image = New-Object Drawing.Bitmap 1376, 212
$graphics = [Drawing.Graphics]::FromImage($image)
$graphics.SmoothingMode = 'AntiAlias'
$graphics.TextRenderingHint = 'AntiAliasGridFit'
$graphics.Clear([Drawing.Color]::Transparent)
$format = [Drawing.StringFormat]::GenericTypographic
$brand = New-Object Drawing.SolidBrush $mint
$text = New-Object Drawing.SolidBrush $white
$hole = New-Object Drawing.SolidBrush $dark

$graphics.TranslateTransform(62, 12)

# Headset, from the front: strap, visor and two lenses.
$strap = New-Object Drawing.Pen $mint, 10
$graphics.DrawArc($strap, 74, 34, 152, 110, 180, 180)
$graphics.FillPath($brand, (New-RoundedPath 50 80 200 92 30))
$graphics.FillEllipse($hole, 82, 100, 50, 50)
$graphics.FillEllipse($hole, 168, 100, 50, 50)
$graphics.FillPolygon($hole, [Drawing.PointF[]]@(
    (New-Object Drawing.PointF 134, 173), (New-Object Drawing.PointF 150, 148), (New-Object Drawing.PointF 166, 173)))

$small = New-Object Drawing.Font 'Bahnschrift', 58, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
$large = New-Object Drawing.Font 'Bahnschrift', 124, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
$graphics.DrawString('PSX VR:', $small, $brand, 300, 10, $format)
$graphics.DrawString('Metal Gear Solid', $large, $text, 294, 60, $format)
$end = 300 + $graphics.MeasureString('PSX VR:', $small, 1000, $format).Width + 24
$line = New-Object Drawing.Pen $mint, 4
$graphics.DrawLine($line, [float]$end, [float]44, [float](290 + $graphics.MeasureString('Metal Gear Solid', $large, 2000, $format).Width), [float]44)

$image.Save($Output, [Drawing.Imaging.ImageFormat]::Png)
$graphics.Dispose(); $image.Dispose()
Write-Host "Wrote $Output"

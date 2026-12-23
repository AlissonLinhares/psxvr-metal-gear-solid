<#
.SYNOPSIS
Draws the launcher's high-resolution logo and its icon from assets/branding/psx-vr-logo.svg.

Uses the Microsoft Edge that comes with Windows as the SVG renderer. Run it again after the
logo changes; the results (psx-vr-logo-large.png, psxvr_mgs.ico) are kept in git.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$branding = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets/branding'
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge is required to draw the logo.' }
$work = Join-Path ([IO.Path]::GetTempPath()) ('psxvr-art-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null

function Save-Page([string]$Body, [int]$Width, [int]$Height, [string]$Output) {
    $page = Join-Path $work 'page.html'
    $html = "<!doctype html><meta charset=utf-8><style>html,body{margin:0;background:transparent;overflow:hidden}svg,img{display:block}</style>$Body"
    [IO.File]::WriteAllText($page, $html, (New-Object Text.UTF8Encoding $false))
    if (Test-Path -LiteralPath $Output) { Remove-Item -LiteralPath $Output }
    $arguments = @('--headless=new', '--disable-gpu', '--no-first-run', '--hide-scrollbars', '--force-device-scale-factor=1',
        '--default-background-color=00000000', "--user-data-dir=`"$work\profile`"", "--window-size=$Width,$Height",
        "--screenshot=`"$Output`"", ('"' + ([Uri]$page).AbsoluteUri + '"'))
    Start-Process -FilePath $edge -ArgumentList $arguments -Wait -WindowStyle Hidden
    if (-not (Test-Path -LiteralPath $Output)) { throw "Edge did not draw $Output" }
}

try {
    $svg = Get-Content -LiteralPath (Join-Path $branding 'psx-vr-logo.svg') -Raw -Encoding UTF8
    $svg = [regex]::Replace($svg, '(?s)<metadata.*?</metadata>', '')
    # Enough pixels for the 530-wide logo of the launcher at 400%.
    $large = $svg -replace '<svg ', '<svg width="2120" height="469" '
    Save-Page $large 2120 469 (Join-Path $work 'large.png')
    Copy-Item -LiteralPath (Join-Path $work 'large.png') -Destination (Join-Path $branding 'psx-vr-logo-large.png') -Force

    # Icon: the logo's own V and R shapes, filled, on its dark background.
    $letters = [regex]::Match($svg, '<path id="l" d="([^"]+)"').Groups[1].Value
    $parts = @([regex]::Matches($letters, 'M[^MZ]+Z') | ForEach-Object { $_.Value } | Where-Object {
        $x = [double]::Parse([regex]::Match($_, '^M([0-9.]+)').Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
        $x -gt 1300 })
    $shape = $parts -join ''
    $sizes = 16, 20, 24, 32, 40, 48, 64, 128, 256
    $images = foreach ($size in $sizes) {
        $file = Join-Path $work "icon$size.png"
        $body = "<svg xmlns='http://www.w3.org/2000/svg' width='$size' height='$size' viewBox='1330 -212 836 836'>" +
            "<rect x='1330' y='-212' width='836' height='836' fill='#050608'/>" +
            "<path d='$shape' fill='#1FEFE4'/></svg>"
        Save-Page $body 256 256 $file
        Add-Type -AssemblyName System.Drawing
        $source = New-Object Drawing.Bitmap $file
        $crop = $source.Clone((New-Object Drawing.Rectangle 0, 0, $size, $size), [Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $memory = New-Object IO.MemoryStream
        $crop.Save($memory, [Drawing.Imaging.ImageFormat]::Png)
        $crop.Dispose(); $source.Dispose()
        , $memory.ToArray()
    }
    $icon = New-Object IO.MemoryStream
    $writer = New-Object IO.BinaryWriter $icon
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; ++$i) {
        $edgeByte = [byte]($sizes[$i] % 256)
        $writer.Write($edgeByte); $writer.Write($edgeByte); $writer.Write([uint16]0)
        $writer.Write([uint16]1); $writer.Write([uint16]32)
        $writer.Write([uint32]$images[$i].Length); $writer.Write([uint32]$offset)
        $offset += $images[$i].Length
    }
    foreach ($image in $images) { $writer.Write([byte[]]$image) }
    [IO.File]::WriteAllBytes((Join-Path $branding 'psxvr_mgs.ico'), $icon.ToArray())
    Copy-Item -LiteralPath (Join-Path $work 'icon256.png') -Destination (Join-Path ([IO.Path]::GetTempPath()) 'psxvr-icon-preview.png') -Force
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }

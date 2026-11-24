[CmdletBinding()]
param(
    [string[]]$Models = @('socom_mk23', 'famas_f1', 'mp5sd', 'psg1', 'nikita', 'stinger', 'grenades', 'c4', 'claymore', 'items'),
    [string]$OutDir = (Join-Path $PSScriptRoot 'build'),
    [switch]$Preview,
    [switch]$Install,
    [string]$Blender = 'C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe'
)
# Builds the scripted VR models with Blender (blender/weapons/*.py, blender/items/items.py).
# -Install copies the .glb + palette .png files into the Godot project
# (renderers/godot/project/vr_models/weapons and .../items), the .blend sources into blend/
# and, with -Preview, the preview renders into previews/.
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$project = Join-Path $PSScriptRoot '..\..\renderers\godot\project\vr_models'
foreach ($model in $Models) {
    $script = if ($model -eq 'items') { Join-Path $PSScriptRoot 'blender\items\items.py' } else { Join-Path $PSScriptRoot "blender\weapons\$model.py" }
    $log = Join-Path $OutDir "$model.log"
    $arguments = @('-b', '--factory-startup', '--python', "`"$script`"", '--', "`"$OutDir`"")
    if ($Preview) { $arguments += '--preview' }
    $process = Start-Process -FilePath $Blender -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if (-not $process.WaitForExit(1800000)) { $process.Kill(); throw "Blender timed out: $model" }
    $text = (Get-Content $log -Raw) + (Get-Content "$log.err" -Raw)
    if ($text -notmatch 'BUILD_DONE|SOCOM_DONE' -or $text -match 'Traceback') {
        Get-Content $log, "$log.err" -Tail 30
        throw "Blender build failed: $model (see $log)"
    }
    Write-Host "built $model"
}
if ($Install) {
    $weapons = Join-Path $project 'weapons'
    $items = Join-Path $project 'items'
    New-Item -ItemType Directory -Force $weapons, $items | Out-Null
    foreach ($file in Get-ChildItem $OutDir -File | Where-Object { $_.Extension -in '.glb', '.png' -and $_.Name -notmatch '_preview_' }) {
        $target = if ($file.Name -like 'vr_item_*') { $items } else { $weapons }
        Copy-Item $file.FullName -Destination $target -Force
    }
    Get-ChildItem $OutDir -Filter '*.blend' | Copy-Item -Destination (Join-Path $PSScriptRoot 'blend') -Force
    Get-ChildItem $OutDir -Filter '*_preview_*.png' | Copy-Item -Destination (Join-Path $PSScriptRoot 'previews') -Force
    Write-Host "installed into $project"
}

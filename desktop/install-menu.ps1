# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Installs MingStarSoft Desktop (MSF) to %LOCALAPPDATA%\Programs\MingStarSoft-Desktop
# and optionally registers "Filter -> MingStarSoft -> MingStarSoft Desktop..." in Photoshop.
# Never overwrites the MingStarSoft UXP plugin or MingStarSoft Lab.

[CmdletBinding()]
param(
    [string]$PhotoshopRoot,
    [switch]$SkipMenu,
    [switch]$SideBySide
)

$ErrorActionPreference = "Stop"
$SrcDir = if (Test-Path (Join-Path $PSScriptRoot "MingStarSoftDesktop.exe")) { $PSScriptRoot } else { Join-Path $PSScriptRoot "dist" }
if (-not (Test-Path (Join-Path $SrcDir "MingStarSoftDesktop.exe"))) {
    throw "MingStarSoftDesktop.exe not found in $SrcDir. Please run build-desktop.ps1 first."
}

$RuntimeFiles = @("worker.cjs","bands.cjs","catalog.cjs","filters.cjs","photo.cjs","interactive.cjs","ranked-stars.cjs","micro-stars.cjs","range-draft.cjs","selection.cjs","zone-masks.cjs","optical-mix.cjs","frame-cache.cjs","presets.cjs","ps-plan.cjs","lab_runner.py","gpu.cjs","koffi.node","KOFFI-LICENSE.txt","engine.js","ps-preamble.js","photoshop.js","LICENSE")
foreach ($name in $RuntimeFiles) {
    if (-not (Test-Path (Join-Path $SrcDir $name))) { throw "Missing runtime file $name" }
}
if (Test-Path (Join-Path $SrcDir "node.exe")) {
    if (-not (Test-Path (Join-Path $SrcDir "NODE-LICENSE.txt"))) { throw "Missing Node runtime license" }
} elseif (-not (Get-Command node.exe -ErrorAction SilentlyContinue)) {
    throw "Node.js is missing. Use the complete Windows package with node.exe."
}
$MenuDir = Join-Path $env:LOCALAPPDATA "Programs\MingStarSoft-Desktop"
$InstallDir = $MenuDir
if ($SideBySide) {
    $InstallDir = Join-Path $env:LOCALAPPDATA "Programs\MingStarSoft-Desktop-0.8.10"
    $launcher = Join-Path $MenuDir "launch-from-ps.cmd"
    if ((Test-Path -LiteralPath $launcher) -and !(Select-String -LiteralPath $launcher -Pattern "(Ming)?StarSoftDesktop\.exe.*--from-ps" -Quiet)) {
        throw "Refusing to replace an unrecognized launcher."
    }
}
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

foreach ($f in (@("MingStarSoftDesktop.exe","NODE-LICENSE.txt") + $RuntimeFiles)) {
    $src = Join-Path $SrcDir $f
    if (Test-Path $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $InstallDir $f) -Force
    }
}
if (Test-Path (Join-Path $SrcDir "node.exe")) {
    Copy-Item -LiteralPath (Join-Path $SrcDir "node.exe") -Destination (Join-Path $InstallDir "node.exe") -Force
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
$cmdPath = Join-Path $InstallDir "launch-from-ps.cmd"
$cmdText = "@echo off`r`nstart `"`" `"%~dp0MingStarSoftDesktop.exe`" --from-ps`r`n"
[System.IO.File]::WriteAllText($cmdPath, $cmdText, $utf8)

if ($SideBySide) {
    foreach ($name in (@("MingStarSoftDesktop.exe") + $RuntimeFiles)) {
        if ((Get-FileHash -LiteralPath (Join-Path $InstallDir $name)).Hash -ne (Get-FileHash -LiteralPath (Join-Path $SrcDir $name)).Hash) {
            throw "Copy failed for $name"
        }
    }
    New-Item -ItemType Directory -Path $MenuDir -Force | Out-Null
    $backup = Join-Path $MenuDir "launch-before-0.8.10.cmd"
    if ((Test-Path -LiteralPath $launcher) -and !(Test-Path -LiteralPath $backup)) {
        Copy-Item -LiteralPath $launcher -Destination $backup
    }
    $cmdText = "@echo off`r`nstart `"`" `"%~dp0..\MingStarSoft-Desktop-0.8.10\MingStarSoftDesktop.exe`" --from-ps`r`n"
    [System.IO.File]::WriteAllText($launcher, $cmdText, $utf8)
}

if ($SkipMenu) {
    Write-Host "[MingStarSoft Desktop] Installed portable app to $InstallDir" -ForegroundColor Green
    return
}

if ([string]::IsNullOrWhiteSpace($PhotoshopRoot)) {
    foreach ($proc in (Get-Process Photoshop -ErrorAction SilentlyContinue)) {
        try {
            if ($proc.Path -and (Test-Path $proc.Path)) {
                $PhotoshopRoot = Split-Path -Parent $proc.Path
                break
            }
        } catch {}
    }
}
if ([string]::IsNullOrWhiteSpace($PhotoshopRoot)) {
    $candidates = Get-ChildItem -LiteralPath (Join-Path $env:ProgramFiles "Adobe") -Directory -Filter "Adobe Photoshop*" -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -ExpandProperty FullName
    foreach ($c in $candidates) {
        if (Test-Path (Join-Path $c "Photoshop.exe")) { $PhotoshopRoot = $c; break }
    }
}
if ([string]::IsNullOrWhiteSpace($PhotoshopRoot)) {
    Write-Host "[MingStarSoft Desktop] App installed to $InstallDir, but Photoshop path was not auto-detected. Pass -PhotoshopRoot to install the Filter menu entry." -ForegroundColor Yellow
    exit 2
}

$psExe = Join-Path $PhotoshopRoot "Photoshop.exe"
$scriptsDir = Join-Path $PhotoshopRoot "Presets\Scripts"
if (-not (Test-Path $psExe) -or -not (Test-Path $scriptsDir)) {
    throw "Invalid PhotoshopRoot: $PhotoshopRoot"
}

$dataRoot = Join-Path $env:LOCALAPPDATA "MingStarSoftDesktop"
New-Item -ItemType Directory -Force -Path $dataRoot | Out-Null
[System.IO.File]::WriteAllText((Join-Path $dataRoot "photoshop.txt"), $psExe, $utf8)

$uid = "9f4c2b81-6e3a-4b12-9a5d-2c8e7f103d44"
$jsxPath = Join-Path $scriptsDir "MingStarSoft-Desktop.jsx"
if ((Test-Path $jsxPath) -and -not (Select-String -LiteralPath $jsxPath -SimpleMatch $uid -Quiet)) {
    throw "Refusing to overwrite unrelated script: $jsxPath"
}

$jsx = @"
/*
<javascriptresource>
<name>MingStarSoft Desktop...</name>
<menu>filter</menu>
<category>MingStarSoft</category>
<enableinfo>true</enableinfo>
<eventid>$uid</eventid>
</javascriptresource>
*/
// SPDX-License-Identifier: LicenseRef-MITNC-1.0
(function(){
  var launch = new File($.getenv("LOCALAPPDATA") + "/Programs/MingStarSoft-Desktop/launch-from-ps.cmd");
  if (!launch.exists || !launch.execute()) {
    alert("MingStarSoft Desktop 未找到，请重新运行 install-menu.ps1。");
  }
})();
"@

[System.IO.File]::WriteAllText($jsxPath, $jsx, $utf8)
$legacyJsx = Join-Path $scriptsDir "StarSoft-Desktop.jsx"
if ((Test-Path -LiteralPath $legacyJsx) -and (Select-String -LiteralPath $legacyJsx -SimpleMatch $uid -Quiet)) {
    Remove-Item -LiteralPath $legacyJsx -Force -ErrorAction SilentlyContinue
}
Write-Host "[MingStarSoft Desktop] Installed app -> $InstallDir" -ForegroundColor Green
Write-Host "[MingStarSoft Desktop] Registered PS Filter menu -> $jsxPath" -ForegroundColor Green
Write-Host "Restart Photoshop and open: Filter -> MingStarSoft -> MingStarSoft Desktop..." -ForegroundColor Cyan

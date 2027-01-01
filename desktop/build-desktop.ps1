# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Build MingStarSoft Desktop (Windows WPF Technical Preview) into desktop\dist\
# Does NOT modify or overwrite the UXP plugin or MingStarSoft Lab.

param(
    [switch]$BundleNode
)

$ErrorActionPreference = "Stop"
$DesktopDir = $PSScriptRoot
$RepoRoot   = Split-Path -Parent $DesktopDir
$DistDir    = Join-Path $DesktopDir "dist"

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

# 1. Extract ps-preamble.js cleanly from MingStarSoft.psjs (0.8.9)
$psjsPath = Join-Path $RepoRoot "MingStarSoft.psjs"
if (-not (Test-Path $psjsPath)) { throw "Missing MingStarSoft.psjs at $psjsPath" }
$psjs = [System.IO.File]::ReadAllText($psjsPath, [System.Text.Encoding]::UTF8)
$splitToken = "try{await starMain("
$idx = $psjs.LastIndexOf($splitToken)
if ($idx -lt 0) { throw "Could not find starMain entry in MingStarSoft.psjs" }
$preamble = $psjs.Substring(0, $idx)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $DistDir "ps-preamble.js"), $preamble, $utf8NoBom)

# 2. Copy runtime JS & LICENSE files
foreach ($module in @("filters.cjs","photo.cjs","interactive.cjs","ranked-stars.cjs","micro-stars.cjs","range-draft.cjs","selection.cjs","zone-masks.cjs","optical-mix.cjs","frame-cache.cjs","presets.cjs","ps-plan.cjs")) {
    Copy-Item -LiteralPath (Join-Path $DesktopDir $module) -Destination $DistDir -Force
    node --check (Join-Path $DistDir $module)
    if ($LASTEXITCODE -ne 0) { throw "Invalid module $module" }
}
Copy-Item -LiteralPath (Join-Path $DesktopDir "lab_runner.py") -Destination $DistDir -Force
$koffi = Join-Path $DesktopDir "vendor\koffi-2.16.2-win32-x64"
Copy-Item -LiteralPath (Join-Path $DesktopDir "gpu.cjs") -Destination $DistDir -Force
Copy-Item -LiteralPath (Join-Path $DesktopDir "bands.cjs") -Destination $DistDir -Force
Copy-Item -LiteralPath (Join-Path $DesktopDir "catalog.cjs") -Destination $DistDir -Force
Copy-Item -LiteralPath (Join-Path $koffi "koffi.node") -Destination $DistDir -Force
Copy-Item -LiteralPath (Join-Path $koffi "LICENSE.txt") -Destination (Join-Path $DistDir "KOFFI-LICENSE.txt") -Force
Copy-Item -LiteralPath (Join-Path $DesktopDir "worker.cjs")   -Destination (Join-Path $DistDir "worker.cjs")   -Force
Copy-Item -LiteralPath (Join-Path $DesktopDir "photoshop.js") -Destination (Join-Path $DistDir "photoshop.js") -Force
Copy-Item -LiteralPath (Join-Path $RepoRoot "plugin\engine.js") -Destination (Join-Path $DistDir "engine.js")  -Force
Copy-Item -LiteralPath (Join-Path $RepoRoot "LICENSE")        -Destination (Join-Path $DistDir "LICENSE")      -Force
Copy-Item -LiteralPath (Join-Path $DesktopDir "PLAN.md")      -Destination (Join-Path $DistDir "PLAN.md")      -Force

if ($BundleNode) {
    $nodeSrc = (Get-Command node.exe -ErrorAction Stop).Source
    $nodeVersion = & $nodeSrc --version
    $notice = Join-Path $DesktopDir "notices\node-$nodeVersion-LICENSE.txt"
    if (-not (Test-Path -LiteralPath $notice)) { throw "Missing Node license for $nodeVersion" }
    Copy-Item -LiteralPath $notice -Destination (Join-Path $DistDir "NODE-LICENSE.txt") -Force
    Copy-Item -LiteralPath $nodeSrc -Destination (Join-Path $DistDir "node.exe") -Force
}

foreach ($legacy in @("StarSoftDesktop.exe","Launch-StarSoftDesktop.cmd")) {
    $lp = Join-Path $DistDir $legacy
    if (Test-Path -LiteralPath $lp) { Remove-Item -LiteralPath $lp -Force -ErrorAction SilentlyContinue }
}
foreach ($name in @("install-menu.ps1","VALIDATION.md","Launch-MingStarSoftDesktop.cmd")) {
    Copy-Item -LiteralPath (Join-Path $DesktopDir $name) -Destination $DistDir -Force
}

# 3. Compile 64-bit WPF MingStarSoftDesktop.exe using built-in .NET Framework 4.x csc.exe
$fw = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
$csc = Join-Path $fw "csc.exe"
if (-not (Test-Path $csc)) { throw "csc.exe not found at $csc" }

$csFile  = Join-Path $DesktopDir "MingStarSoftDesktop.cs"
$exeFile = Join-Path $DistDir "MingStarSoftDesktop.exe"

# Embed the engine's grade values, core styles, and slider limits, so the packaged UI cannot drift.
$controls = Join-Path $DistDir "controls.json"
node -e "const {controls,grades,coreStyles,filterKeys}=require(process.argv[1]);require('fs').writeFileSync(process.argv[2],JSON.stringify({controls,grades,coreStyles,filterKeys}))" (Join-Path $DistDir "worker.cjs") $controls
if ($LASTEXITCODE -ne 0) { throw "Control schema generation failed" }
$iconIco = Join-Path $DesktopDir "assets\MingStarSoft.ico"
$iconPng = Join-Path $DesktopDir "assets\MingStarSoft_Icon_128.png"
if (-not (Test-Path $iconIco)) { throw "Missing icon at $iconIco" }
if (-not (Test-Path $iconPng)) { throw "Missing icon PNG at $iconPng" }
$cscArgs = @(
    "/resource:$controls,StarSoft.Controls",
    "/resource:$iconPng,StarSoft.AppIcon",
    "/win32icon:$iconIco",
    "/nologo",
    "/optimize+",
    "/platform:x64",
    "/target:winexe",
    "/utf8output",
    "/out:$exeFile",
    "/reference:$fw\WPF\PresentationCore.dll",
    "/reference:$fw\WPF\PresentationFramework.dll",
    "/reference:$fw\WPF\WindowsBase.dll",
    "/reference:$fw\System.Xaml.dll",
    "/reference:$fw\System.Web.Extensions.dll",
    "/reference:$fw\System.IO.Compression.dll"
    $csFile
    (Join-Path $DesktopDir "Projects.cs")
    (Join-Path $DesktopDir "Lab.cs")
    (Join-Path $DesktopDir "LabWindow.cs")
    (Join-Path $DesktopDir "Controls.cs")
    (Join-Path $DesktopDir "Filters.cs")
    (Join-Path $DesktopDir "Photo.cs")
    (Join-Path $DesktopDir "Curves.cs")
    (Join-Path $DesktopDir "UPoint.cs")
    (Join-Path $DesktopDir "StarSelection.cs")
    (Join-Path $DesktopDir "StarRange.cs")
    (Join-Path $DesktopDir "MaskPreview.cs")
    (Join-Path $DesktopDir "Interaction.cs")
    (Join-Path $DesktopDir "Viewport.cs")
    (Join-Path $DesktopDir "PersonalPresets.cs")
    (Join-Path $DesktopDir "PhotoshopEdit.cs")
    (Join-Path $DesktopDir "Motion.cs")
    (Join-Path $DesktopDir "StartupIntro.cs")
    (Join-Path $DesktopDir "Drawer.cs")
)

Write-Host "[MingStarSoft Desktop] Compiling $exeFile..." -ForegroundColor Cyan
& $csc @cscArgs
if ($LASTEXITCODE -ne 0) { throw "csc.exe failed with exit code $LASTEXITCODE" }

# 4. Syntax-check JS components
node -e "const f=require('fs');new (Object.getPrototypeOf(async()=>{}).constructor)(f.readFileSync(process.argv[1],'utf8'))" (Join-Path $DistDir "photoshop.js")
if ($LASTEXITCODE -ne 0) { throw "Photoshop bridge syntax check failed" }
node --check (Join-Path $DistDir "gpu.cjs")
if ($LASTEXITCODE -ne 0) { throw "GPU module syntax check failed" }
node --check (Join-Path $DistDir "bands.cjs")
if ($LASTEXITCODE -ne 0) { throw "bands.cjs syntax check failed" }
node --check (Join-Path $DistDir "catalog.cjs")
if ($LASTEXITCODE -ne 0) { throw "catalog.cjs syntax check failed" }
node --check (Join-Path $DistDir "worker.cjs")
if ($LASTEXITCODE -ne 0) { throw "worker.cjs syntax check failed" }
node --check (Join-Path $DistDir "engine.js")
if ($LASTEXITCODE -ne 0) { throw "engine.js syntax check failed" }

Write-Host "[MingStarSoft Desktop] Build succeeded:" -ForegroundColor Green
Get-ChildItem $DistDir | Select-Object Name, @{n='KB';e={[math]::Round($_.Length/1KB,1)}} | Format-Table -AutoSize

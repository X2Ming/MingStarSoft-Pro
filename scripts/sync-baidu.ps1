# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
#
# 将当前构建好的 MingStarSoft (MSF) Windows / macOS 安装包同步至百度网盘同步空间：
# - Windows\最新版\ 与 macOS\最新版\ 仅保留当前最新版本（网盘文件夹分享链接永久有效）
# - Windows\历史版本\vX.Y.Z\ 与 macOS\历史版本\vX.Y.Z\ 自动归档并保留所有历史版本
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File scripts\sync-baidu.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\sync-baidu.ps1 -Build
#   powershell -ExecutionPolicy Bypass -File scripts\sync-baidu.ps1 -SyncRoot "G:\BaiduSyncdisk\MingStarSoft"

param(
    [string]$SyncRoot = $(if ($env:STARSOFT_BAIDU_SYNC_DIR) { $env:STARSOFT_BAIDU_SYNC_DIR } else { "G:\BaiduSyncdisk\MingStarSoft" }),
    [switch]$Build
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

if ($Build) {
    Write-Host "[MingStarSoft] Running build.cjs..." -ForegroundColor Cyan
    Push-Location $RepoRoot
    try {
        node scripts\build.cjs
        if ($LASTEXITCODE -ne 0) { throw "build.cjs failed with exit code $LASTEXITCODE" }
    } finally {
        Pop-Location
    }
}

$manifestPath = Join-Path $RepoRoot "plugin\manifest.json"
if (-not (Test-Path $manifestPath)) { throw "Manifest not found: $manifestPath" }
$manifest = Get-Content -Raw -Encoding UTF8 $manifestPath | ConvertFrom-Json
$ver = [string]$manifest.version
if (-not $ver) { throw "Could not read version from manifest.json" }

$winZip = Join-Path $RepoRoot "MingStarSoft-$ver-Windows.zip"
$macZip = Join-Path $RepoRoot "MingStarSoft-$ver-macOS.zip"
$winDoc = Join-Path $RepoRoot "installer\安装教程.md"
$macDoc = Join-Path $RepoRoot "installer\安装与使用说明-macOS.md"
$licFile = Join-Path $RepoRoot "LICENSE"

foreach ($req in @($winZip, $macZip, $winDoc, $macDoc, $licFile)) {
    if (-not (Test-Path $req)) {
        throw "Required release artifact missing: $req (run with -Build first)"
    }
}

$syncParent = Split-Path -Parent $SyncRoot
if (-not (Test-Path $syncParent)) {
    throw "Baidu Netdisk sync drive/folder not found: $syncParent"
}

$winLatest = Join-Path $SyncRoot "Windows\最新版"
$winHist   = Join-Path $SyncRoot "Windows\历史版本\v$ver"
$macLatest = Join-Path $SyncRoot "macOS\最新版"
$macHist   = Join-Path $SyncRoot "macOS\历史版本\v$ver"

foreach ($d in @($SyncRoot, $winLatest, $winHist, $macLatest, $macHist)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# 1. Update Windows\最新版 (remove older MingStarSoft/StarSoft-*.zip, keep only latest)
Get-ChildItem -Path $winLatest -Filter "*StarSoft-*.zip" -File | Remove-Item -Force
Copy-Item -LiteralPath $winZip -Destination (Join-Path $winLatest (Split-Path -Leaf $winZip)) -Force
Copy-Item -LiteralPath $winDoc -Destination (Join-Path $winLatest "安装教程.md") -Force

# 2. Archive Windows\历史版本\v<ver> (never deletes previous versions)
Copy-Item -LiteralPath $winZip -Destination (Join-Path $winHist (Split-Path -Leaf $winZip)) -Force

# 3. Update macOS\最新版 (remove older MingStarSoft/StarSoft-*.zip, keep only latest)
Get-ChildItem -Path $macLatest -Filter "*StarSoft-*.zip" -File | Remove-Item -Force
Copy-Item -LiteralPath $macZip -Destination (Join-Path $macLatest (Split-Path -Leaf $macZip)) -Force
Copy-Item -LiteralPath $macDoc -Destination (Join-Path $macLatest "安装与使用说明-macOS.md") -Force

# 4. Archive macOS\历史版本\v<ver> (never deletes previous versions)
Copy-Item -LiteralPath $macZip -Destination (Join-Path $macHist (Split-Path -Leaf $macZip)) -Force

# 5. Copy canonical LICENSE and write root 更新说明.txt
Copy-Item -LiteralPath $licFile -Destination (Join-Path $SyncRoot "LICENSE") -Force

$nowStr = Get-Date -Format "yyyy-MM-dd"
$histVers = Get-ChildItem -Path (Join-Path $SyncRoot "Windows\历史版本") -Directory | Sort-Object Name -Descending | ForEach-Object { $_.Name }
$histLine = ($histVers -join ", ")

$readmeText = @"
MingStarSoft (MSF) 星点强化与光学柔焦（Photoshop 原生插件）
================================================
当前最新版本：v$ver（$nowStr）
【最新更新一句话】v0.8.1 升级连通星核高精度定心（圆斑与柔焦精准同心）、自动圆斑丝滑柔边（半径 0.5×–8.0×）与第 ③ 步柔焦上限（1000% / 3.00×，根治小星点裂隙），并新增打开/切页 0ms 读取前显隐检查（识别旧强化组、柔焦层与柔光组）、第 ③ 步一键开/关强化组及改完蒙版直接重出柔焦层。

已归档历史版本：$histLine

目录说明
--------
1. Windows\最新版\      ：Windows 用户直接下载此目录里的 ZIP（含一键安装脚本与 .ccx）
2. macOS\最新版\        ：Mac 用户直接下载此目录里的 ZIP（解压拖入 PS 的 Plug-ins 目录）
3. 历史版本\            ：保留历代版本压缩包，方便回退或对照
4. MingStarSoft 使用手册.docx：精简图文使用手册（推荐新手先看）

使用前提（重要）
----------------
- 支持 Photoshop 2024 / 2025 / 2026（v25 及以上），Win / macOS 通用。
- 本插件不含 AI 去星，需先用 SXT / Siril / StarNet++ 分离星点：
  * 已有「独立黑底星点层」：只单选该星点层再打开 MingStarSoft；
  * 只有「有星原图 + 去星背景」：同时选中这两层（上下顺序不限，可在第 ① 步手动交换），插件按 PS 差值自动提取星点；
  * 图层需为普通像素层（如带智能对象角标，请先右键栅格化）。

开源仓库与分流地址
------------------
GitHub：https://github.com/X2Ming/StarSoft
开源协议：MIT + NO CLAUDE License (MITNC-1.0)，详见同目录 LICENSE 文件。
"@

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $SyncRoot "更新说明.txt"), $readmeText, $utf8NoBom)

Write-Host ""
Write-Host "[MingStarSoft] Synced v$ver to Baidu Netdisk Sync Space: $SyncRoot" -ForegroundColor Green
Get-ChildItem -Path $SyncRoot -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($SyncRoot.Length + 1)
    $kb = [math]::Round($_.Length / 1KB, 1)
    Write-Host ("  {0,-52} {1,8} KB" -f $rel, $kb)
}

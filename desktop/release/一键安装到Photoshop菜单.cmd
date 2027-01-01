@echo off
rem SPDX-License-Identifier: LicenseRef-MITNC-1.0
rem Copyright (c) 2026 X2Ming
chcp 65001 >nul
echo [MingStarSoft Pro 0.9.1 Beta 2] 正在安装到本机并注册 Photoshop 滤镜菜单...
echo 提示：如果 Photoshop 安装在自定义目录，建议先打开 Photoshop 再运行本脚本以便自动识别路径。
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0MingStarSoftDesktop\install-menu.ps1"
echo.
if %errorlevel% equ 0 (
    echo 安装完成！请重启 Photoshop，在「滤镜 - MingStarSoft - MingStarSoft Desktop...」打开。
) else (
    echo 安装未完成（错误码 %errorlevel%），请检查上方提示。未找到 Photoshop 时，请先打开它再试。
)
pause
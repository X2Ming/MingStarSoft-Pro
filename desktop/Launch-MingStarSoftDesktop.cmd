@echo off
rem SPDX-License-Identifier: LicenseRef-MITNC-1.0
if exist "%~dp0MingStarSoftDesktop.exe" (
    start "" "%~dp0MingStarSoftDesktop.exe" %*
) else (
    start "" "%~dp0dist\MingStarSoftDesktop.exe" %*
)

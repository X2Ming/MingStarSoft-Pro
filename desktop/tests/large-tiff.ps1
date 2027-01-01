# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Scratch)
$ErrorActionPreference='Stop'
$fw="C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
foreach($a in @("WPF\WindowsBase","WPF\PresentationCore","WPF\PresentationFramework","System.Web.Extensions","System.IO.Compression")) { Add-Type -Path "$fw\$a.dll" }
$asm=[Reflection.Assembly]::LoadFrom("$PSScriptRoot\..\dist\MingStarSoftDesktop.exe")
$folder=Join-Path $Scratch 'jobs\300'
$src=Join-Path $folder 'composite.u16'
$dst=Join-Path $Scratch 'large-300MP.tif'
$dir=Join-Path $Scratch ("readback-"+[Guid]::NewGuid().ToString("N"))
$null=New-Item -ItemType Directory -Path $dir
$timer=[Diagnostics.Stopwatch]::StartNew()
[StarSoftDesktop.TiffIO]::WriteRgb16Tiff($src,$dst,20000,15000,300,[StarSoftDesktop.Colors]::Find("sRGB IEC61966-2.1"))
"TIFF written $($timer.Elapsed)"
$info=$null
[StarSoftDesktop.TiffIO]::LoadTiffPairToJob($dst,$dst,$false,$false,$dir,[Action[int,string]]{param($p,$m)},[ref]$info)
if($info.Width -ne 20000 -or $info.Height -ne 15000 -or $info.Depth -ne 16){throw "Invalid metadata"}
foreach($key in 'in','bg'){
 $sha=[Security.Cryptography.SHA256]::Create()
 for($y=0;$y -lt 15000;$y+=256){
  $data=[IO.File]::ReadAllBytes("$dir\$key-$y.bin")
  $null=$sha.TransformBlock($data,0,$data.Length,$null,0)
 }
 $null=$sha.TransformFinalBlock([byte[]]@(),0,0)
 $digest=[Security.Cryptography.SHA256]::Create()
 $stream=[IO.File]::OpenRead($src)
 try{$expected=[BitConverter]::ToString($digest.ComputeHash($stream))}finally{$stream.Dispose();$digest.Dispose()}
 if([BitConverter]::ToString($sha.Hash) -ne $expected){throw "16-bit data mismatch"}
 $sha.Dispose()
}
"PASS 300MP 16-bit TIFF written and read back twice, identical RGB, $($timer.Elapsed), peak MB $([int]((Get-Process -Id $PID).PeakWorkingSet64/1MB))"

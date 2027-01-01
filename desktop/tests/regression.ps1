# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Headless .NET integration checks. Never open Photoshop or an existing user document.
$ErrorActionPreference="Stop"
$fw="C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
foreach($a in @("WPF\WindowsBase","WPF\PresentationCore","WPF\PresentationFramework","System.Web.Extensions","System.IO.Compression")) { Add-Type -Path "$fw\$a.dll" }
$asm=[Reflection.Assembly]::LoadFrom("$PSScriptRoot\..\dist\MingStarSoftDesktop.exe")
$dir=Join-Path $env:TEMP ("StarSoftTests-"+[Guid]::NewGuid().ToString("N"))
$null=New-Item -ItemType Directory -Path $dir
foreach($slot in @('DataRoot','JobsRoot','CatalogRoot')){
 [StarSoftDesktop.AppPaths].GetField($slot).SetValue($null,"$dir\$slot")
}
if([StarSoftDesktop.AppPaths]::JobsRoot -ne "$dir\JobsRoot"){throw "Isolation failed"}
$typ=$asm.GetType('StarSoftDesktop.MainWindow')
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$inst=New-Object StarSoftDesktop.MainWindow
$job=$typ.GetMethod('CreateFreshJob',$flags).Invoke($inst,$null)
$first=$typ.GetField('_ioCts',$flags).GetValue($inst)
if($first.IsCancellationRequested){throw 'Cancelled on first read'}
$job=$typ.GetMethod('CreateFreshJob',$flags).Invoke($inst,$null)
$second=$typ.GetField('_ioCts',$flags).GetValue($inst)
if(!$first.IsCancellationRequested -or $second.IsCancellationRequested){throw "Cancellation leaked"}
$typ.GetMethod('ShutdownSession',$flags).Invoke($inst,$null)
"PASS fresh session, old token revoked"
$s="$dir\sample.bin"
$t="$dir\guard.tif"
[IO.File]::WriteAllBytes($s,[byte[]](1,2,3,4,5,6))
[IO.File]::WriteAllText($t,'existing')
foreach($inputPath in @($s,"$dir\missing")){
 $err=$false
 try{[StarSoftDesktop.TiffIO]::WriteRgb16Tiff($inputPath,$t,100,100,300,$null)}catch{$err=$true}
 if(!$err -or [IO.File]::ReadAllText($t) -ne 'existing'){throw 'overwrite guard failed'}
}
"PASS atomic output on short and missing input"
$srgb=[StarSoftDesktop.Colors]::Find("sRGB IEC61966-2.1")
$adobe=[StarSoftDesktop.Colors]::Find("Adobe RGB (1998)")
if(!$srgb){throw 'Missing Windows sRGB profile'}
$raw=New-Object byte[] (64*300*6)
[IO.File]::WriteAllBytes($s,$raw)
[StarSoftDesktop.TiffIO]::WriteRgb16Tiff($s,$t,64,300,300,$srgb)
if($adobe){
 [StarSoftDesktop.TiffIO]::WriteRgb16Tiff($s,"$dir\other.tif",64,300,300,$adobe)
 $ref=$null;$err=$false
 try{[StarSoftDesktop.TiffIO]::LoadTiffPairToJob($t,"$dir\other.tif",$false,$false,$dir,[Action[int,string]]{param($p,$m)},[ref]$ref)}
 catch{if($_.Exception.Message -match 'ICC'){$err=$true}else{throw}}
 if(!$err){throw "Mixed ICC accepted"}
 $info=New-Object StarSoftDesktop.SourceInfo
 $info.Width=64;$info.Height=300;$info.Profile="Adobe RGB (1998)";$info.IccBytes=$adobe
 [IO.File]::WriteAllBytes("$dir\icc.bin",$adobe)
 $rgb=[byte[]](@(175,50,35)*(64*300))
 [IO.File]::WriteAllBytes("$dir\test.rgb",$rgb)
 $out=[StarSoftDesktop.Colors]::Display($dir,"test.rgb",$info)
 if($out.Length -ne $rgb.Length -or $out[0] -eq $rgb[0] -or $out[0] -ne $out[$out.Length-3]){throw "ICC display conversion failed"}
 "PASS mixed profiles rejected, Adobe RGB converted for preview"
}

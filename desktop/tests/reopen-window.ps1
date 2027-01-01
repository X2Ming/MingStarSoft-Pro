# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Fixture)
$ErrorActionPreference='Stop'
$fw="C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
foreach($a in @("WPF\WindowsBase","WPF\PresentationCore","WPF\PresentationFramework","System.Web.Extensions","System.IO.Compression")) { Add-Type -Path "$fw\$a.dll" }
$dist=(Resolve-Path "$PSScriptRoot\..\dist").Path
$asm=[Reflection.Assembly]::LoadFrom("$dist\MingStarSoftDesktop.exe")
$dir=Join-Path (Split-Path -Parent $Fixture) ("ui-"+[Guid]::NewGuid().ToString("N"))
$null=New-Item -ItemType Directory -Path "$dir\source"
[StarSoftDesktop.AppPaths].GetField("BaseDir").SetValue($null,$dist)
foreach($slot in @('DataRoot','JobsRoot','CatalogRoot')){
 [StarSoftDesktop.AppPaths].GetField($slot).SetValue($null,"$dir\$slot")
}
if([StarSoftDesktop.AppPaths]::JobsRoot -ne "$dir\JobsRoot"){throw 'isolation'}
Get-ChildItem -LiteralPath $Fixture -File | Where-Object {$_.Name -match '^(source\.json|(in|bg)-\d+\.bin)$'} | Copy-Item -Destination "$dir\source"
$hist=ConvertFrom-Json -InputObject (Get-Content "$Fixture\history.json" -Raw -Encoding UTF8)
$h=($hist.entries | Where-Object {$_.settings.step -eq 2})[0]
$h.settings.detail.sky=2
$hist.entries=@($h)
$hist.active=0
[IO.File]::WriteAllText("$dir\source\history.json",(ConvertTo-Json -InputObject $hist -Depth 12 -Compress),[Text.UTF8Encoding]::new($false))
$proj="$dir\step2.starsoft"
[StarSoftDesktop.ProjectIO]::Save("$dir\source",$proj,[Threading.CancellationToken]::None)
$typ=$asm.GetType('StarSoftDesktop.MainWindow')
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$inst=New-Object StarSoftDesktop.MainWindow
[Threading.SynchronizationContext]::SetSynchronizationContext((New-Object Windows.Threading.DispatcherSynchronizationContext))
function Read-PrivateField([string]$field){return $typ.GetField($field,$flags).GetValue($inst)}
function Wait-Results {
 $deadline=[DateTime]::Now.AddSeconds(45)
 do{
   $frame=New-Object Windows.Threading.DispatcherFrame
   $null=[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,[Action]{$frame.Continue=$false})
   [Windows.Threading.Dispatcher]::PushFrame($frame)
   Start-Sleep -Milliseconds 30
   if([DateTime]::Now -gt $deadline){throw 'Timed out'}
 }while(!(Read-PrivateField '_ready'))
}
function Get-MaskValues {
 $knobs=Read-PrivateField '_knobs'
 $values=foreach($name in @('black','white','gamma','smooth','grad')){ $knobs[$name].Value }
 if(($values -join ',') -ne ((Read-PrivateField '_resolvedMaskOpt') -join ',')){throw 'Displayed levels differ from mask'}
 "sky=$((Read-PrivateField '_params').detail['sky']) resolved=$((Read-PrivateField '_resolvedMaskOpt') -join ',') displayed=$($values -join ',')"
}
try{
 $typ.GetMethod("BeginOpenProject",$flags).Invoke($inst,@($proj))
 Wait-Results
 "on reopen step=$((Read-PrivateField '_params').step) renderStep=$(Read-PrivateField '_renderStep') softStage=$(Read-PrivateField '_softStage')"
 $typ.GetField('_draggingPan',$flags).SetValue($inst,$true)
 if($typ.GetProperty('ActiveCompareStage',$flags).GetValue($inst,$null) -ne 1){throw 'Reopened step 2 must compare before boost'}
 "pan stage=$($typ.GetProperty('ActiveCompareStage',$flags).GetValue($inst,$null))"
 $typ.GetField('_draggingPan',$flags).SetValue($inst,$false)
 $typ.GetMethod("GoToStep",$flags).Invoke($inst,@(1))
 Wait-Results
 Get-MaskValues
 $sliders=Read-PrivateField '_knobs'
 $expected=[int[]](Read-PrivateField '_resolvedMaskOpt').Clone()
 $expected[3]++
 $sliders['smooth'].Value++
 Wait-Results
 Get-MaskValues
 if(($expected -join ',') -ne ((Read-PrivateField '_resolvedMaskOpt') -join ',')){throw 'Feather changed another level'}
 $typ.GetMethod("GoToStep",$flags).Invoke($inst,@(3))
 Wait-Results
 $sliders['amount'].Value=0
 Wait-Results
 $typ.GetMethod('BeginAdjustment',$flags).Invoke($inst,@($sliders['amount']))
 if($typ.GetProperty('ActiveCompareStage',$flags).GetValue($inst,$null) -ne 2 -or (Read-PrivateField '_imgBefore').Source -ne (Read-PrivateField '_afterBmp')){throw 'Zero strength should keep boost during drag'}
 "from amount=0 drag stage=$($typ.GetProperty('ActiveCompareStage',$flags).GetValue($inst,$null)) hint=$((Read-PrivateField '_dragHint').Text)"
}finally{$typ.GetMethod('ShutdownSession',$flags).Invoke($inst,$null)}

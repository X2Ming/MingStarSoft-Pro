# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# A hidden WPF presentation source exercises the actual spring and layout.
$ErrorActionPreference="Stop"
foreach($a in 'WindowsBase','PresentationCore','PresentationFramework'){Add-Type -AssemblyName $a}
$dist=(Resolve-Path "$PSScriptRoot\..\dist").Path
$asm=[Reflection.Assembly]::LoadFrom("$dist\MingStarSoftDesktop.exe")
$directory=Join-Path $env:TEMP ("starsoft-motion-"+[guid]::NewGuid().ToString('N'))
foreach($key in 'DataRoot','JobsRoot','CatalogRoot'){
 [StarSoftDesktop.AppPaths].GetField($key).SetValue($null,"$directory\$key")
}
$w=New-Object StarSoftDesktop.MainWindow
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
function Get-Widget($key){$w.GetType().GetField($key,$flags).GetValue($w)}
$card=Get-Widget '_historyCard'
$root=$w.Content
$w.Content=$null
$sourceParams=[Windows.Interop.HwndSourceParameters]::new("StarSoft isolated layout",1380,830)
$sourceParams.WindowStyle=[int]::MinValue
$src=[Windows.Interop.HwndSource]::new($sourceParams)
function Update-Frame {
 $f=New-Object Windows.Threading.DispatcherFrame
 $null=[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,[Action]{$f.Continue=$false})
 [Windows.Threading.Dispatcher]::PushFrame($f)
 $root.UpdateLayout()
}
try {
 $src.RootVisual=$root
 Update-Frame
 if(!$card.IsLoaded){throw 'not mounted'}
 $list=Get-Widget '_history'
 (Get-Widget '_historyEmpty').Visibility='Collapsed'
 1..1000|ForEach-Object {$null=$list.Items.Add([PSCustomObject]@{TimeLabel='02/03  08:01:15';StageLabel='StarSoft';ValuesLabel="test $_"})}
 $list.SelectedIndex=999
 $hook=$card.GetType().GetField('_hooked',$flags)
 $frame=$card.GetType().GetMethod('OnFrame',$flags)
 # Measure rendered layout changes even if the Dispatcher drains multiple frames between probes.
 $heights=New-Object 'System.Collections.Generic.List[int]'
 $observe=[Windows.SizeChangedEventHandler]{param($sender,$eventArgs)
  if($eventArgs.HeightChanged){$heights.Add([int]$eventArgs.NewSize.Height)}
 }
 $card.add_SizeChanged($observe)
 foreach($open in $true,$false){
  $heights.Clear()
  $ts=[Diagnostics.Stopwatch]::StartNew()
  $card.SetExpanded($open,$true)
  do {
   Start-Sleep -Milliseconds 10
   if($hook.GetValue($card)){$frame.Invoke($card,@($null,$null))}
   Update-Frame
   if($ts.ElapsedMilliseconds -gt 3000){throw 'spring did not settle'}
  }while($hook.GetValue($card))
  if(($heights|Sort-Object -Unique).Count -lt 4){throw "No intermediate frames for expanded=$open, heights=$($heights -join ',')"}
  if($open -and !$list.ItemContainerGenerator.ContainerFromIndex(999)){throw 'active record invisible'}
  if($open -and $list.ItemContainerGenerator.ContainerFromIndex(300)){throw 'list virtualization off'}
  "PASS expanded=$open intermediate heights $($heights -join ',')"
 }
 $card.remove_SizeChanged($observe)
 $card.IsExpanded=$true
 Update-Frame
 $card.IsExpanded=$false
 Update-Frame
 $card.SetExpanded($true,$false)
 Update-Frame
 if($hook.GetValue($card) -or $list.Opacity -ne 1){throw 'toggle left animation hook'}
 "PASS rapid reversal and idle unhook"
}finally{$src.Dispose()}

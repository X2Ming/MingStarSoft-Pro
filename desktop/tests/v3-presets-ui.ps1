# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Wait-Library {
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do{Update-UiQueue; Start-Sleep -Milliseconds 6
  if($timer.Elapsed.TotalSeconds -gt 15){throw 'Library timeout'}
 }while((Read-StateField '_isBusyIo') -or !(Read-StateField '_sheet'))
}
function Get-LibraryElement($key) {
 $queue=New-Object 'Collections.Generic.Queue[System.Windows.DependencyObject]'
 $queue.Enqueue((Read-StateField '_sheet'))
 while($queue.Count){
  $el=$queue.Dequeue()
  if($el -is [Windows.FrameworkElement] -and $el.Name -eq $key){return $el}
  for($j=0;$j -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($el);$j++){
   $queue.Enqueue([Windows.Media.VisualTreeHelper]::GetChild($el,$j))
  }
 }
 throw "Element $key not found"
}
function Invoke-PresetButton($name){
 $b=Get-LibraryElement $name
 $b.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
}
try{
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project);Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 $m=$inst.AddUPointAt('point',.4,.52);Wait-Frame
 $m=$inst.AddUPointAt('line',.75,.34);Wait-Frame
 (Read-StateField '_upSlOp').Value=77;Wait-Frame
 $hash=Get-PreviewDigest ((Read-StateField '_jobDir')+'\after.rgb')
 Invoke-TestMethod 'ShowPersonalPresets';Wait-Library
 (Get-LibraryElement 'PresetName').Text='4283 2 + 4'
 (Get-LibraryElement 'PresetPositions').SetChecked($true,$false,$true)
 Invoke-PresetButton 'SavePersonal';Wait-Library
 Save-StageScreen 'presets'
 Invoke-TestMethod 'CloseSheet'
 (Read-StateField '_upSlOp').Value=12;Wait-Frame
 $n=(Read-StateField '_history').Items.Count
 Invoke-TestMethod 'ShowPersonalPresets';Wait-Library
 Invoke-PresetButton 'UsePersonal'
 Update-UiQueue
 if((Read-StateField '_sheet')){Wait-Library}
 if((Read-StateField '_sheet')){Invoke-PresetButton 'ConfirmPersonal'}
 while((Read-StateField '_isBusyIo')){Update-UiQueue;Start-Sleep -Milliseconds 9}
 Wait-Frame
 $p=Read-StateField '_params'
 if($p.localMasks[-1].op -ne 77 -or (Read-StateField '_history').Items.Count -ne ($n+1) -or (Get-PreviewDigest ((Read-StateField '_jobDir')+'\after.rgb')) -ne $hash){throw 'Preset did not restore exact image'}
 Invoke-TestMethod 'BrowseHistory' @($false);Wait-Frame
 if((Read-StateField '_params').localMasks[-1].op -ne 12){throw 'Preset undo failed'}
 Invoke-TestMethod 'ShowPersonalPresets';Wait-Library
 Invoke-PresetButton 'DeletePersonal';Wait-Library
 Invoke-PresetButton 'ConfirmPersonal';Wait-Library
 if((Get-ChildItem "$dir\DataRoot\presets-v1\*.json").Count){throw 'Preset deletion failed'}
 "PASS WPF presets save, pixel-identical apply, single undo, delete, guards $dir"
}finally{Invoke-TestMethod 'ShutdownSession'}

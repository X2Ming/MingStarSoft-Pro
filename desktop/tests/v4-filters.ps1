# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Get-StageFilters([int]$step){
 (Read-StateField '_params').filters | Where-Object {$_.step -eq $step}
}
function Get-ActiveRow([int]$step){Get-StageFilters $step | Where-Object {$_.selected}}
function Invoke-FilterButton([string]$field){
 $button=Read-StateField $field
 $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
 Update-UiQueue
}
function Wait-FilterPreview {
 $timer=[diagnostics.stopwatch]::StartNew()
 do {
  Update-UiQueue
  if($timer.Elapsed.TotalSeconds -gt 10){throw "Mask timed out"}
  Start-Sleep -Milliseconds 12
 }while((Read-StateField '_maskPending') -or (Read-StateField '_liveInFlight') -or (Read-StateField '_drawingQueued'))
}
try{
 "output $dir"
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project);Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'FitViewport'
 foreach($step in 1..3){
  Invoke-TestMethod 'GoToStep' @($step);Wait-Frame
  $p=Read-StateField '_params'
  $key=@('','inner','opacity','amount')[$step]
  $old=$p.detail[$key]
  $first=$inst.AddUPointAt('point',.5,.5)
  if($first.polarity -ne 'add'){throw 'Plain placement must add'}
  Invoke-TestMethod 'ToggleUPointAddMode' @('line')
  # Simulate the Alt state captured on the toolbar, without sending global keystrokes.
  $typ.GetField('_subtractArmed',$flags).SetValue($inst,$true)
  Invoke-TestMethod 'UpdatePlacementHint'
  if(!(Read-StateField '_upointReadout').Text.Contains('减去')){throw 'minus hint'}
  $hostView=Read-StateField '_viewportHost'
  $placed=Invoke-TestMethod 'TryBeginUPointGesture' @([Windows.Point]::new($hostView.ActualWidth*.45,$hostView.ActualHeight*.78))
  if(!$placed){throw 'Canvas placement failed'}
  Wait-Frame
  $a=Get-ActiveRow $step
  if($a.masks.Count -ne 2 -or $a.masks[1].kind -ne 'line' -or $a.masks[1].polarity -ne 'exclude'){throw "wrong child masks $step"}
  Invoke-FilterButton '_bwButton';Wait-FilterPreview
  if(!(Read-StateField '_grayBytes')){throw "mask missing $step"}
  Invoke-FilterButton '_bwButton'
  $d=Get-ExportDigest
  Invoke-TestMethod 'AddFilter' @($false)
  $b=Get-ActiveRow $step
  if($b.masks -or $b.detail[$key] -ne $old -or $b.id -eq $a.id){throw 'new filter state'}
  $second=$inst.AddUPointAt('line',.7,.58)
  (Read-StateField '_knobs')[$key].Value=32
  (Read-StateField '_filterOpacity').Value=64
  Wait-Frame
  $both=Get-ExportDigest
  if($both -eq $d -and $step -eq 1 -and !$real){throw 'second layer had no effect'}
  $before=(Read-StateField '_history').Items.Count
  Invoke-TestMethod 'SelectFilter' @([string]$a.id);Wait-Frame
  if($p.detail[$key] -ne $old -or $a.masks.Count -ne 2 -or $b.masks.Count -ne 1){throw "parameter leak at step $step old=$old actual=$($p.detail[$key]) masks=$($a.masks.Count),$($b.masks.Count)"}
  if((Get-ExportDigest) -ne $both -or (Read-StateField '_history').Items.Count -ne $before){throw 'focus changed pixels/history'}
  Invoke-TestMethod 'MoveFilter' @([string]$b.id,[int]0);Wait-Frame
  Invoke-TestMethod 'AddFilter' @($true);Wait-Frame
  $copy=Get-ActiveRow $step
  if($copy.masks[0].id -eq $first.id -or [Object]::ReferenceEquals($copy.masks[0],$first)){throw 'mask aliased'}
  $copy.masks[0].op=27
  if($first.op -ne 100){throw 'copy not deep'}
  Invoke-TestMethod 'RemoveFilter' @([string]$copy.id);Wait-Frame
  if(@(Get-StageFilters $step).Count -ne 2){throw 'delete failed'}
  Invoke-TestMethod 'SelectFilter' @([string]$a.id);Wait-Frame
  Invoke-TestMethod 'ShowMaskInspector' @($true)
  (Read-StateField '_inspector').ScrollToTop()
  Update-UiQueue
  Save-StageScreen "step-$step"
  "PASS step $step positive/negative, B&W, copy, independent values, focus, reorder, delete"
 }
 $saved="$dir\filters.starsoft"
 $export=Get-ExportDigest
 [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$saved,[Threading.CancellationToken]::None)
 Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame
 if((Read-StateField '_params').filters.Count -ne 6){throw 'wrong row count after reopen'}
 if($export -ne (Get-ExportDigest)){throw '16-bit reopen mismatch'}
 Invoke-TestMethod 'BrowseHistory' @($false);Wait-Frame
 if((Read-StateField '_params').filters.Count -ne 7){throw 'undo failed'}
 Invoke-TestMethod 'BrowseHistory' @($true);Wait-Frame
 if((Get-ExportDigest) -ne $export){throw 'redo failed'}
 "PASS v4 WPF 6 filters, 9 masks, undo, redo and reopen $saved"
}finally{Invoke-TestMethod 'ShutdownSession'}

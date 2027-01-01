# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Wait-MaskPreview {
 $clock=[Diagnostics.Stopwatch]::StartNew()
 do {
  Update-UiQueue
  if($clock.Elapsed.TotalSeconds -gt 30){throw "mask timeout"}
  Start-Sleep -Milliseconds 5
 }while((Read-StateField '_maskPending') -or (Read-StateField '_liveInFlight') -or (Read-StateField '_drawingQueued'))
}
function Invoke-MaskButton([string]$field){
 $b=Read-StateField $field
 $b.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
 Update-UiQueue
}
function Get-MaskBytes {
 $bytes=$typ.GetField('_grayBytes',$flags).GetValue($inst)
 if(!$bytes -or $bytes.Length -gt 502000 -or (Read-StateField '_maskImage').Visibility -ne 'Visible'){throw "no bounded mask $( (Read-StateField '_lblStatus').Text )"}
 $digest=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($digest.ComputeHash($bytes))}finally{$digest.Dispose()}
}
function Save-MaskFrame([string]$name){
 for($j=0;$j -lt 12;$j++){Update-UiQueue;Start-Sleep -Milliseconds 20}
 Save-StageScreen $name
}
try{
 "output $dir"
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project); Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(1);Wait-Frame
 Invoke-TestMethod 'FitViewport'
 Invoke-TestMethod 'InspectMask' @(1);Wait-Frame
 $n=(Read-StateField '_history').Items.Count
 $sl=(Read-StateField '_knobs')['black']
 Invoke-TestMethod 'BeginAdjustment' @($sl)
 $sl.Value=4;Wait-MaskPreview
 $first=Get-MaskBytes
 $gray=Read-StateField '_gray'
 foreach($v in 8..26){$sl.Value=$v}
 Wait-MaskPreview
 if($first -eq (Get-MaskBytes) -or $typ.GetProperty('Comparing',$flags).GetValue($inst,$null) -or $gray -ne (Read-StateField '_gray')){throw 'no live grayscale change or buffer not reused'}
 if($n -ne (Read-StateField '_history').Items.Count){throw 'live mask added history'}
 Invoke-TestMethod 'EndAdjustment' @($sl);Wait-Frame
 $gray=$null
 if($n+1 -ne (Read-StateField '_history').Items.Count){throw 'drag must commit once'}
 $l=$inst.AddUPointAt('line',.42,.81)
 $l.angle=-.12;$l.gap=.24;$l.lm=100;$l.chr=100;$l.polarity='exclude'
 $p=$inst.AddUPointAt('point',.55,.46)
 $p.rx=.19;$p.ry=.26;$p.lm=81;$p.chr=77;$p.df=84;$p.op=87
 Invoke-TestMethod 'RefreshUPointPanel';Wait-Frame
 if((Read-StateField '_params').zoneMasks.Count -ne 2 -or (Read-StateField '_starActions').Visibility -ne 'Collapsed'){throw 'zone controls'}
 Save-MaskFrame '01-galaxy'
 Invoke-MaskButton '_soloBtn';Wait-MaskPreview
 $solo=Get-MaskBytes
 Save-MaskFrame '01-solo'
 $sl=Read-StateField '_upSlOp'
 Invoke-TestMethod 'BeginAdjustment' @($sl);$sl.Value=54;Wait-MaskPreview
 if($solo -eq (Get-MaskBytes)){throw 'solo weight did not change'}
 Invoke-TestMethod 'EndAdjustment' @($sl);Wait-Frame;Wait-MaskPreview
 Invoke-MaskButton '_soloBtn'
 if((Read-StateField '_gray') -or (Read-StateField '_grayBytes')){throw 'solo retained'}
 foreach($step in 2,3){
  Invoke-TestMethod 'GoToStep' @($step);Wait-Frame
  $first=(Read-StateField '_brightStars')[0]
  $src=Read-StateField '_source'
  $cx=($first.X+.5)*(Read-StateField '_divisor')/$src.Width
  $cy=($first.Y+.5)*(Read-StateField '_divisor')/$src.Height
  $q=$inst.AddUPointAt('point',.35,.63)
  $q.rx=.36;$q.ry=.31;$q.lm=100;$q.chr=100
  $l=$inst.AddUPointAt('line',.4,.85);$l.polarity='exclude';$l.angle=-.18;$l.gap=.21;$l.lm=100;$l.chr=100
  $p=$inst.AddUPointAt('point',$cx,$cy)
  $p.rx=.34;$p.ry=.28;$p.lm=100;$p.chr=100;$p.df=63
  Invoke-TestMethod 'RefreshUPointPanel';Wait-Frame
  $n=(Read-StateField '_history').Items.Count
  $file=(Read-StateField '_jobDir')+'\after.rgb'
  $after=Get-PreviewDigest $file
  Invoke-MaskButton '_bwButton'
  $current=Get-MaskBytes
  if(!(Read-StateField '_marks')[$p.id].Length){throw "no hits in step $step"}
  Save-MaskFrame "0$step-current"
  $selector=Read-StateField '_bwScope'
  $selector.SetSelectedIndex(1,$false)
  $selector.GetType().GetField('SelectedIndexChanged',$flags).GetValue($selector).Invoke(1)
  Update-UiQueue
  if(!(Read-StateField '_bwAll') -or $current -eq (Get-MaskBytes)){throw 'combined view missing'}
  Save-MaskFrame "0$step-all"
  if($after -ne (Get-PreviewDigest $file) -or $n -ne (Read-StateField '_history').Items.Count){throw 'view contaminated output'}
  $sl=Read-StateField '_upSlOp'
  $maskFile=(Read-StateField '_jobDir')+'\hits.bin'
  $marks=Get-PreviewDigest $maskFile
  Invoke-TestMethod 'BeginAdjustment' @($sl)
  foreach($v in 90..72){$sl.Value=$v}
  Wait-MaskPreview
  if($marks -eq (Get-PreviewDigest $maskFile)){throw "live hits stale step $step $((Read-StateField '_lblStatus').Text)"}
  Invoke-TestMethod 'EndAdjustment' @($sl); Wait-Frame
  if((Read-StateField '_history').Items.Count -ne $n+1){throw 'mask history drift'}
  Invoke-TestMethod 'SetViewMode' @(2)
  if((Read-StateField '_bwMask') -or (Read-StateField '_gray') -or (Read-StateField '_grayBytes')){throw 'split did not release mask'}
  Invoke-TestMethod 'SetViewMode' @(0)
 }
 'PASS grayscale preview, coalesced drag, solo, current/all, live hits, history, release'
}finally{Invoke-TestMethod 'ShutdownSession'}

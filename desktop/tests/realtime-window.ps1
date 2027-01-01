# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Run real WPF dispatcher, controls, viewport, worker and history, without seizing the user's pointer.
param([Parameter(Mandatory=$true)][string]$Scratch,[Parameter(Mandatory=$true)][string]$Project,[switch]$Curves,[switch]$Ranges)
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Set-TestField($key,$value){$typ.GetField($key,$flags).SetValue($inst,$value)}
function Wait-Live {
 $watch=[Diagnostics.Stopwatch]::StartNew()
 do{Update-UiQueue;Start-Sleep -Milliseconds 4;if($watch.Elapsed.TotalSeconds -gt 6){throw 'worker timed out'}}while(Read-StateField '_liveInFlight')
}
function Test-Drag([string]$kind,[string]$field=''){
 $bw=$kind -eq 'bw'
 $count=(Read-StateField '_history').Items.Count
 $slider=$null
 if($kind -eq 'curve'){
  $slider=Read-StateField '_plot'
  Set-TestField '_draggingCurve' $true
  Invoke-TestMethod 'BeginAdjustment' @($slider)
 }elseif($field){
  $slider=if($kind -eq 'stars'){Get-RangeItem ([int]$field.Substring(8)) 'Position'}else{(Read-StateField '_knobs')[$field]}
  if(!$slider){throw "missing $field"}
  Invoke-TestMethod 'BeginAdjustment' @($slider)
 }else{
  $m=Invoke-TestMethod 'ActiveUPoint'
  if(!$m){throw 'missing active mask'}
  Set-TestField '_draggingUPoint' $true
  Set-TestField '_upointDragAction' 'move'
  Set-TestField '_upointDragStartSrc' (Invoke-TestMethod 'ScreenToSourcePx' @([Windows.Point]::new(300,270)))
  Set-TestField '_upointDragSnapshot' ($m.Clone())
 }
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $frames=@{};$n=0;$first=$null
 $dig=[Security.Cryptography.SHA256]::Create()
 do{
  $t=[math]::Min(1.0,$timer.Elapsed.TotalMilliseconds/950)
  if($kind -eq 'curve'){Invoke-TestMethod 'MoveActivePoint' @([int]110,[int](90-75*$t),$true)}
  elseif($field){$slider.Value=[math]::Round((.08+.78*$t)*$slider.Maximum)}
  else{
   $x=if($bw){300+250*$t}else{300-260*$t}
   $y=if($bw){270+165*$t}else{270-95*$t}
   Invoke-TestMethod 'UpdateUPointDrag' @([Windows.Point]::new($x,$y))
  }
  $n++
  Update-UiQueue
  if($bw){
   if((Read-StateField '_maskImage').Visibility -eq 'Visible'){$b=$typ.GetField('_grayBytes',$flags).GetValue($inst)}else{$b=$null}
  }elseif((Read-StateField '_imgLive').Visibility -eq 'Visible'){
   $img=Read-StateField '_liveBmp'
   $b=[byte[]]::new($img.PixelWidth*$img.PixelHeight*3)
   $img.CopyPixels($b,3*$img.PixelWidth,0)
   if($kind -eq 'protect'){
    for($k=0;$k -lt $b.Length;$k+=1221){
     if($b[$k] -ne $b[$k+1] -or $b[$k] -ne $b[$k+2]){throw 'protection preview flashed RGB'}
    }
   }
  }else{$b=$null}
  if($null -ne $b){
   $key=[BitConverter]::ToString($dig.ComputeHash($b))
   if(!$frames.ContainsKey($key)){$frames[$key]=$timer.ElapsedMilliseconds}
   if($null -eq $first){$first=$timer.ElapsedMilliseconds}
  }
  Start-Sleep -Milliseconds 9
 }while($t -lt 1)
 $dig.Dispose()
 $elapsed=$timer.ElapsedMilliseconds
 Wait-Live
 "$kind $field updates=$n frames=$($frames.Count) ms=$elapsed firstMs=$first"
 if($frames.Count -lt 2){throw "no continuous motion $((Read-StateField '_lblStatus').Text)"}
 if($count -ne (Read-StateField '_history').Items.Count){throw 'intermediate frames in history'}
 if($bw){Save-StageScreen 'mask'}
 if($kind -eq 'curve'){
  Set-TestField '_draggingCurve' $false
  Invoke-TestMethod 'CommitCurve'
  Invoke-TestMethod 'EndAdjustment' @($slider)
 }elseif($field){Invoke-TestMethod 'EndAdjustment' @($slider)}else{Invoke-TestMethod 'FinishUPointDrag' @($true)}
 if(!$bw -and (Read-StateField '_isRendering') -and (Read-StateField '_imgLive').Visibility -ne 'Visible'){throw 'last draft disappeared too early'}
 Wait-Frame 35
 if((Read-StateField '_history').Items.Count -ne ($count+1)){throw 'expected a single undo step'}
 if((Read-StateField '_imgLive').Visibility -eq 'Visible'){throw 'stale draft after settle'}
}
try{
 "output $dir"
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
 Wait-Frame 65
 Invoke-TestMethod 'FitViewport';Update-UiQueue
 if($Ranges){
  function Get-RangeItem([int]$step,[string]$name){
   $panel=(Read-StateField '_ranges')[$step]
   return $panel.GetType().GetField($name,$flags).GetValue($panel)
  }
  function Set-RankNumber([int]$step,[int]$n){
   $panel=(Read-StateField '_ranges')[$step]
   (Get-RangeItem $step 'Count').Text=[string]$n
   $panel.GetType().GetField('Edited',$flags).SetValue($panel,$true)
   Invoke-TestMethod 'CommitRangeCount' @($step)
   Wait-Frame 32
   $state=Get-RangeItem $step 'Last'
   if(!$state -or $state.actual -ne $n -or $state.exact -ne $n){throw "expected $n actual $($state.actual) total $($state.total)"}
  }
  foreach($j in @(2,3)){
   Invoke-TestMethod 'GoToStep' @([int]$j)
   Wait-Frame 30
   if(!(Get-RangeItem $j 'Last')){Invoke-TestMethod 'ActivateRange' @([int]$j);Wait-Frame 30}
   $state=Get-RangeItem $j 'Last'
   if(!$state){throw 'no range reply'}
   "rank step=$j total=$($state.total) extra=$($state.extra)"
   Test-Drag 'stars' ('rangepos'+$j)
   $key=if($j -eq 2){'boost'}else{'soft'}
   Test-Drag 'edge' ($key+'Fade')
   Set-RankNumber $j 0
   Set-RankNumber $j (7*$j)
   $view=Get-RangeItem $j 'View'
   $view.SetSelectedIndex(1,$false);Invoke-TestMethod 'RefreshRangeOverlay'
   if((Read-StateField '_rangeMap').Visibility -ne 'Visible'){throw 'ring overlay missing'}
   (Read-StateField '_inspector').ScrollToTop();Update-UiQueue
   Save-StageScreen ('selected'+$j)
   $view.SetSelectedIndex(2,$false);Invoke-TestMethod 'RefreshRangeOverlay'
   Save-StageScreen ('map'+$j)
   $view.SetSelectedIndex(0,$false);Invoke-TestMethod 'RefreshRangeOverlay'
   $check=(Read-StateField '_checks')[$key+'Fine']
   $check.SetChecked($true,$false,$true);Wait-Frame 30
   if((Get-RangeItem $j 'Last').total -ne ($state.total+$state.extra)){throw 'pool switch'}
  }
  Invoke-TestMethod 'AddFilter' @($false);Wait-Frame 30
  Set-RankNumber 3 37
  $p=Read-StateField '_params'
  $p.GetType().GetMethod('CaptureFilters',$flags).Invoke($p,$null)
  $rows=@($p.filters|Where-Object {$_.step -eq 3})
  if($rows.Length -ne 2 -or $rows[0].detail['softCount'] -ne 21 -or $rows[1].detail['softCount'] -ne 37){throw 'independent counts lost'}
  $saved="$dir\ranges.starsoft"
  $hash=Get-ExportDigest
  [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$saved,[Threading.CancellationToken]::None)
  Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame 35
  if((Get-ExportDigest) -ne $hash){throw '16-bit digest changed on reopen'}
  if((Get-RangeItem 3 'Last').actual -ne 37){throw 'wrong N on reopen'}
  "PASS WPF slider + fade, one history per drag, typed N, overlays, fine stars, independent layers, 16-bit reopen $hash"
  return
 }
 if($Curves){
  if((Read-StateField '_params').step -ne 1){Invoke-TestMethod 'GoToStep' @(1);Wait-Frame 25}
  Set-TestField '_region' ([int]0)
  Invoke-TestMethod 'ShowMaskInspector' @($false)
  Wait-Frame 25
  $knobs=Read-StateField '_knobs'
  $checks=Read-StateField '_checks'
  $checks['graded'].SetChecked($true,$false,$true);Wait-Frame 30
  Test-Drag 'slider' 'inner'
  Test-Drag 'sliderGrade' 'magMiddle'
  $value=$knobs['inner'].Value
  $sliderHash=Get-ExportDigest
  Invoke-TestMethod 'SetCurveMode' @([int]1);Wait-Frame 30
  if($knobs['inner'].IsEnabled -or !$knobs['outer'].IsEnabled -or (Read-StateField '_params').inCurve){throw 'expected exclusive new curve'}
  if((Read-StateField '_params').detail['curveGraded']){throw 'grade state leaked'}
  Invoke-TestMethod 'SetAcrPointForTest' @([int]110,[int]50)
  Invoke-TestMethod 'CommitCurve';Wait-Frame 30
  Test-Drag 'curve'
  $checks['curveGraded'].SetChecked($true,$false,$true);Wait-Frame 30
  Test-Drag 'curveGrade' 'curveMagFine'
  Invoke-TestMethod 'InspectMask' @([int]2);Wait-Frame 30
  Test-Drag 'protect' 'curveMagMain'
  Invoke-TestMethod 'InspectMask' @([int]0);Wait-Frame 30
  $curveHash=Get-ExportDigest
  if($curveHash -eq $sliderHash){throw 'modes identical'}
  $scroll=Read-StateField '_inspector';$scroll.ScrollToVerticalOffset([math]::Max(0.,$scroll.ScrollableHeight-205));Update-UiQueue
  Save-StageScreen 'curve'
  Invoke-TestMethod 'SetCurveMode' @([int]0);Wait-Frame 30
  if($value -ne $knobs['inner'].Value -or (Get-ExportDigest) -ne $sliderHash){throw 'slider not restored'}
  Save-StageScreen 'slider'
  Invoke-TestMethod 'SetCurveMode' @([int]1);Wait-Frame 30
  if((Get-ExportDigest) -ne $curveHash){throw 'curve not restored'}
  $saved="$dir\curves.starsoft"
  [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$saved,[Threading.CancellationToken]::None)
  Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame 35
  if((Get-ExportDigest) -ne $curveHash -or (Read-StateField '_params').detail['inCurveMode'] -ne 1){throw 'v5 reopen failed'}
  "PASS modes, independent grades, WPF continuous drag, one undo per gesture, 16-bit reopen $curveHash"
  return
 }
 $photo=(Read-StateField '_params').photo
 if($photo){Test-Drag 'slider' 'pfAmount'}else{
  Invoke-TestMethod 'GoToStep' @(3);Wait-Frame 25
  Test-Drag 'slider' 'amount'
 }
 if($photo){
  $m=$inst.AddUPointAt('point',.74,.39)
  Wait-Frame 20
  Test-Drag 'point'
  Invoke-TestMethod 'InspectNative';Wait-Live
  if(!(Read-StateField '_nativeShown') -or (Read-StateField '_nativePair').Visibility -ne 'Visible'){throw "native inspection failed"}
  Invoke-TestMethod 'InspectNative'
  if((Read-StateField '_imgLive').Visibility -eq 'Visible'){throw "native overlay not dismissed"}
  Set-TestField '_liveSoftEnabled' $true
  $m=$inst.AddUPointAt('line',.75,.55)
  $m.polarity='exclude'
  Wait-Frame 20
  Test-Drag 'line'
  $btn=Read-StateField '_bwButton'
  $btn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
  Wait-Live
  Test-Drag 'bw'
 }
 "PASS WPF draft/mask updates and undo boundaries"
}finally{Invoke-TestMethod 'ShutdownSession'}

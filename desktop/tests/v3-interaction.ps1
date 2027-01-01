# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Wait-Auxiliary {
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do{Update-UiQueue;Start-Sleep -Milliseconds 24
 if($timer.Elapsed.TotalSeconds -gt 100){throw 'Auxiliary view timed out'}
 }while((Read-StateField '_liveInFlight') -or (Read-StateField '_livePending'))
}
try {
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
 Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 Invoke-TestMethod 'FitViewport'
 # Only pre-v4 recipe masks own a local brightness threshold. Modern
 # spatial masks use the filter's controls and do not serialize that key.
 $recipe=Invoke-TestMethod 'EnsureFilter'
 $recipe.legacy=$true
 $m=$inst.AddUPointAt('point',.56,.33);Wait-Frame
 $sl=Read-StateField '_upSlOp'
 if(!(Invoke-TestMethod 'SetTypedValue' @($sl,'64.0',[int]1))){throw 'valid numeric value rejected'}
 Wait-Frame
 if((Read-StateField '_params').localMasks[-1].op -ne 64){throw 'input lost'}
 if((Invoke-TestMethod 'SetTypedValue' @($sl,'invalid',[int]1)) -or (Invoke-TestMethod 'SetTypedValue' @($sl,'145',[int]1))){throw 'invalid/clipped input accepted'}
 $thr=Read-StateField '_upSlThr'
 if(!(Invoke-TestMethod 'SetTypedValue' @($thr,'3.1',[int]10))){throw 'typed threshold rejected'}
 Wait-Frame
 if((Read-StateField '_params').localMasks[-1].threshold -ne 31){throw 'decimal scaling'}
 $before=(Read-StateField '_params').localMasks[-1].rx
 Invoke-TestMethod 'ResizeActiveMask' @($true,$false);Wait-Frame
 $after=(Read-StateField '_params').localMasks[-1].rx
 if($after -le $before){throw 'bracket radius'}
 $historyCount=(Read-StateField '_history').Items.Count
 Invoke-TestMethod 'BrowseHistory' @($false);Wait-Frame
 if([math]::Abs((Read-StateField '_params').localMasks[-1].rx-$before) -gt .00001){throw 'undo'}
 Invoke-TestMethod 'BrowseHistory' @($true);Wait-Frame
 if([math]::Abs((Read-StateField '_params').localMasks[-1].rx-$after) -gt .00001){throw 'redo'}
 if((Read-StateField '_history').Items.Count -ne $historyCount){
  Copy-Item -LiteralPath ((Read-StateField '_jobDir')+'\history.json') -Destination "$dir\redo-mismatch.json"
  throw "redo created a duplicate entry ($dir)"
 }
 Invoke-TestMethod 'SetViewMode' @(2);Update-UiQueue
 if((Read-StateField '_splitGrip').Visibility -ne 'Visible'){throw 'split handle missing'}
 Save-StageScreen 'split'
 Invoke-TestMethod 'SetViewMode' @(0)
 Invoke-TestMethod 'InspectNative';Wait-Auxiliary
 if(!(Read-StateField '_nativeShown') -or (Read-StateField '_liveBmp').PixelWidth -le 10){throw 'native preview missing'}
 Save-StageScreen 'native'
 Invoke-TestMethod 'InspectNative'
 (Read-StateField '_liveSoftSwitch').SetChecked($true,$false,$true)
 $n=(Read-StateField '_history').Items.Count
 Invoke-TestMethod 'BeginAdjustment' @($sl)
 foreach($v in (1..35)){$sl.Value=10+$v;Update-UiQueue}
 Wait-Auxiliary
 if((Read-StateField '_imgLive').Visibility -ne 'Visible' -or (Read-StateField '_history').Items.Count -ne $n){throw 'live view or history'}
 Invoke-TestMethod 'EndAdjustment' @($sl);Wait-Frame
 if((Read-StateField '_params').localMasks[-1].op -ne 45 -or (Read-StateField '_history').Items.Count -ne ($n+1)){throw 'stale commit'}
 (Read-StateField '_step3Params').SetExpanded($false,$false)
 (Read-StateField '_upointCard').SetExpanded($true,$false)
 Invoke-TestMethod 'SaveWorkspace'
 (Read-StateField '_step3Params').SetExpanded($true,$false)
 Invoke-TestMethod 'LoadWorkspace'
 if((Read-StateField '_step3Params').IsExpanded){throw 'fold state'}
 Save-StageScreen 'controls'
 'PASS manual inputs, radius, undo/redo, split labels, native and 35 rapid local updates, preferences'
}finally{Invoke-TestMethod 'ShutdownSession'}
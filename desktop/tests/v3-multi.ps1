# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Assert-Multi([int]$count){
 $m=(Read-StateField '_params').localMasks
 if($m.Count -ne $count -or @($m|Group-Object id).Count -ne $count){throw 'mask count or unique id'}
 if((Read-StateField '_upointListPanel').Children.Count -ne $count){throw 'row count'}
 if((Read-StateField '_upointCard').Visibility -ne 'Visible' -or (Read-StateField '_pages')[2].Visibility -ne 'Collapsed'){throw 'active editor buried under globals'}
}
try{
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project);Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 Invoke-TestMethod 'FitViewport'
 $start=(Read-StateField '_params').localMasks.Count
 $startWS=[diagnostics.process]::GetCurrentProcess().WorkingSet64
 foreach($j in $start..31){
  $kind=if($j%2){'line'}else{'point'}
  $m=$inst.AddUPointAt($kind,(.14+.102*($j%8)),(.13+.22*[math]::Floor($j/8)))
  $m.op=90-$j
  if($j -eq 2){Wait-Frame;Assert-Multi 3; Save-StageScreen 'mixed-3'}
 }
 Wait-Frame;Assert-Multi 32
 $last=(Read-StateField '_params').localMasks[31]
 if((Read-StateField '_canvasPoint').IsEnabled -or (Read-StateField '_canvasLine').IsEnabled){throw 'limit missing'}
 if((Read-StateField '_upointScroll').ActualHeight -gt 154 -or (Read-StateField '_upointScroll').VerticalOffset -lt 5){throw 'last row not visible'}
 $initial=[string]$last.id
 $cacheRow=(Read-StateField '_upointListPanel').Children[4]
 $s=Read-StateField '_upSlOp'
 $s.Value=77;Wait-Frame
 if(![object]::ReferenceEquals($cacheRow,(Read-StateField '_upointListPanel').Children[4])){throw 'rebuilt unchanged rows'}
 if((Read-StateField '_params').localMasks[31].op -ne 77 -or (Read-StateField '_params').localMasks[4].op -ne 86){throw 'edits leaked'}
 $cacheRow.Child.Children[1].SetChecked($false,$false,$true);Wait-Frame
 if((Read-StateField '_params').localMasks[4].on){throw 'switch edited stale mask'}
 Invoke-TestMethod 'ResizeActiveMask' @($true,$false);Wait-Frame
 if((Read-StateField '_params').localMasks[31].gap -le .12){throw 'line bracket failed'}
 Save-StageScreen 'mixed-32'
 Invoke-TestMethod 'RemoveUPointById' @($initial);Wait-Frame
 Assert-Multi 31
 Invoke-TestMethod 'BrowseHistory' @($false);Wait-Frame
 Assert-Multi 32
 if((Read-StateField '_params').localMasks[31].id -ne $initial){throw 'undo mask id'}
 $file="$dir\32masks.starsoft"
 [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$file,[Threading.CancellationToken]::None)
 Invoke-TestMethod 'BeginOpenProject' @($file);Wait-Frame
 Assert-Multi 32
 if((Read-StateField '_params').localMasks[4].on -or (Read-StateField '_params').localMasks[31].op -ne 77){throw 'reopen'}
 Invoke-TestMethod 'ShowMaskInspector' @($false)
 if((Read-StateField '_pages')[2].Visibility -ne 'Visible'){throw 'could not get back to global'}
 "PASS 32 masks memory delta MiB=$([math]::Round(([diagnostics.process]::GetCurrentProcess().WorkingSet64-$startWS)/1MB,2)) in $dir"
}finally{Invoke-TestMethod 'ShutdownSession'}

# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Get-ActionNames {
 $panel=(Read-StateField '_sheet').Children[0].Child
 return @($panel.Children[$panel.Children.Count-1].Children|ForEach-Object{$_.Name})
}
try{
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project);Wait-Frame
 $job=Read-StateField '_jobDir'
 # Only the local export test dispatches a write, using a stub host.
 Save-StageScreen 'local-export'
 $typ.GetField('_isRendering',$flags).SetValue($inst,$true)
 Invoke-TestMethod 'UpdateActionButtons'
 if((Read-StateField '_btnWritePs').IsEnabled -or (Read-StateField '_btnExportTiff').IsEnabled){throw 'stale frame can be exported'}
 $typ.GetField('_isRendering',$flags).SetValue($inst,$false)
 Invoke-TestMethod 'UpdateActionButtons'
 Test-LocalOutput
 [IO.File]::WriteAllText("$job\ps-link.json",'{}')
 Invoke-TestMethod 'BeginWriteToPhotoshop' @($false)
 if(Read-StateField '_sheet'){throw 'offline link bypass'}
 $sourceInfo=Read-StateField '_source'
 $sourceInfo.FromPhotoshop=$true
 Invoke-TestMethod 'UpdateActionButtons'
 if(!(Read-StateField '_btnWritePs').IsEnabled -or (Read-StateField '_btnWritePs').Content -notlike '*PS*'){throw 'lost Photoshop return action'}
 (Read-StateField '_btnWritePs').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
 Update-UiQueue
 if((Get-ActionNames) -join '/' -ne 'CancelReturn/NewResultGroup/UpdateHalos'){throw 'missing update choice'}
 Save-StageScreen 'ps-return'
 Invoke-TestMethod 'CloseSheet'
 Invoke-TestMethod 'ShowResultChoices' @('Invalid identity')
 Update-UiQueue
 if((Get-ActionNames) -join '/' -ne 'CancelReturn/NewResultGroup'){throw 'unsafe choice still active'}
 Invoke-TestMethod 'CloseSheet'
 $sourceInfo.FromPhotoshop=$false
 $saved="$dir\offline.msf"
 [StarSoftDesktop.ProjectIO]::Save($job,$saved,[Threading.CancellationToken]::None)
 Invoke-TestMethod 'BeginOpenProject' @($saved);Wait-Frame
 if((Test-Path -LiteralPath ((Read-StateField '_jobDir')+'\ps-link.json')) -or (Read-StateField '_source').FromPhotoshop){throw 'PS link leaked into project'}
 Test-LocalOutput 'offline-msf.tif'
 'PASS WPF update and new-group choices, safe fallback, offline project isolation'
}finally{Invoke-TestMethod 'ShutdownSession'}

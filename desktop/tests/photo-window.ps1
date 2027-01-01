# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Scratch,[string]$InputPhoto="$env:windir\Web\Screen\img102.jpg",[string]$StarProject='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $InputPhoto -Harness
try{
 "output $dir"
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginLoadTiffPair' @([string]$InputPhoto,$null,$false,$false)
 Wait-Frame 20
 $params=Read-StateField '_params'
 if(!$params.photo -or $params.step -ne 1 -or !$params.manual -or $params.filters.Count -ne 1){throw 'initial filter missing'}
 if((Read-StateField '_stepSeg').Visibility -ne 'Collapsed'){throw 'incorrect stage picker'}
 if((Read-StateField '_photoPane').Visibility -ne 'Visible'){throw 'photo panel missing'}
 Invoke-TestMethod 'FitViewport';Update-UiQueue
 $slider=(Read-StateField '_knobs')['pfAmount']
 $count=(Read-StateField '_history').Items.Count
 Invoke-TestMethod 'BeginAdjustment' @($slider)
 $slider.Value=83
 $slider.Value=88
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do{Update-UiQueue;Start-Sleep -Milliseconds 15;if($timer.Elapsed.TotalSeconds -gt 5){throw 'live timeout'}}while(Read-StateField '_liveInFlight')
 if(!(Test-Path -LiteralPath ((Read-StateField '_jobDir')+'\live.rgb'))){throw 'live frame missing'}
 if($count -ne (Read-StateField '_history').Items.Count){throw 'extra undo'}
 Invoke-TestMethod 'EndAdjustment' @($slider);Wait-Frame 15
 if((Read-StateField '_history').Items.Count -ne ($count+1)){throw 'step count'}
 if((Read-StateField '_params').filters[0].detail['pfAmount'] -ne 88){throw 'slider capture'}
 Invoke-TestMethod 'PickLook' @(1);Wait-Frame 15
 Invoke-TestMethod 'AddFilter' @($false);Wait-Frame 15
 Invoke-TestMethod 'PickLook' @(5);Wait-Frame 15
 (Read-StateField '_inspector').ScrollToTop()
 Update-UiQueue
 Save-StageScreen 'photo'
 $m=$inst.AddUPointAt('point',.65,.35)
 Invoke-TestMethod 'ParametersChanged';Wait-Frame 15
 $p=Read-StateField '_params'
 if($p.filters.Count -ne 2 -or $p.filters[0].detail['pfStyle'] -ne 1 -or $p.filters[1].detail['pfStyle'] -ne 5 -or $p.filters[0].masks -or $p.filters[1].masks.Count -ne 1){throw 'not independent'}
 $saved="$dir\photo.starsoft"
 $hash=Get-ExportDigest
 $meta=Read-StateField '_source'
 $job=Read-StateField '_jobDir'
 [StarSoftDesktop.TiffIO]::WriteChecked("$job\composite.u16","$dir\out.tif",$meta.Width,$meta.Height,$meta.Dpi,$meta.IccBytes,[Threading.CancellationToken]::None)
 [StarSoftDesktop.ProjectIO]::Save($job,$saved,[Threading.CancellationToken]::None)
 Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame 15
 Test-LocalOutput
 if((Get-ExportDigest) -ne $hash){throw 'reopen parity'}
 Invoke-TestMethod 'BrowseHistory' @($false);Wait-Frame 15
 if((Read-StateField '_params').filters[1].masks){throw 'undo'}
 Invoke-TestMethod 'BrowseHistory' @($true);Wait-Frame 15
 if((Get-ExportDigest) -ne $hash){throw 'redo parity'}
 if($StarProject){
  Invoke-TestMethod 'BeginOpenProject' @([string]$StarProject);Wait-Frame 25
  if((Read-StateField '_params').photo -or (Read-StateField '_params').filters.Count -ne 6 -or (Read-StateField '_stepSeg').Visibility -ne 'Visible'){throw 'cannot return to stars'}
 }
 "PASS photo WPF live, two layers, child mask, TIFF, project, undo, redo $hash"
}finally{Invoke-TestMethod 'ShutdownSession'}

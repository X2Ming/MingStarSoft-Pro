# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Project,[Parameter(Mandatory=$true)][string]$Scratch,[switch]$PreviewOnly,[switch]$Large)
$ErrorActionPreference='Stop'
function Read-PreviewHash([string]$file) {
 $algo=[Security.Cryptography.SHA256]::Create()
 $stream=[IO.File]::OpenRead($file)
 try{return [pscustomobject]@{Hash=[BitConverter]::ToString($algo.ComputeHash($stream))}}finally{$algo.Dispose();$stream.Dispose()}
}
$fw="C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
foreach($a in @("WPF\WindowsBase","WPF\PresentationCore","WPF\PresentationFramework","System.Web.Extensions","System.IO.Compression")) { Add-Type -Path "$fw\$a.dll" }
$dist=(Resolve-Path "$PSScriptRoot\..\dist").Path
$asm=[Reflection.Assembly]::LoadFrom("$dist\MingStarSoftDesktop.exe")
$dir=Join-Path $Scratch ("window-"+[Guid]::NewGuid().ToString("N"))
[StarSoftDesktop.AppPaths].GetField("BaseDir").SetValue($null,$dist)
foreach($slot in @('DataRoot','JobsRoot','CatalogRoot')){
 [StarSoftDesktop.AppPaths].GetField($slot).SetValue($null,"$dir\$slot")
}
if([StarSoftDesktop.AppPaths]::JobsRoot -ne "$dir\JobsRoot"){throw "Isolation failed"}
$typ=$asm.GetType('StarSoftDesktop.MainWindow')
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$inst=New-Object StarSoftDesktop.MainWindow
$sync=New-Object Windows.Threading.DispatcherSynchronizationContext
[Threading.SynchronizationContext]::SetSynchronizationContext($sync)
function Read-InternalValue([string]$field){return $typ.GetField($field,$flags).GetValue($inst)}
function Wait-RenderedOutput {
 $deadline=[DateTime]::Now.AddSeconds(240)
 do{
   $frame=New-Object Windows.Threading.DispatcherFrame
   $null=[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,[Action]{$frame.Continue=$false})
   [Windows.Threading.Dispatcher]::PushFrame($frame)
   Start-Sleep -Milliseconds 45
   if([DateTime]::Now -gt $deadline){throw 'Timed out'}
 }while(!(Read-InternalValue '_ready'))
 $p=Read-InternalValue '_params'
 $count=$typ.GetField('_history',$flags).GetValue($inst).Items.Count
 "ready= $($p.shrink), $($p.boost), $($p.soft), $($p.range), $($p.sat), $($p.follow) count=$count"
}

function Run-Control([string]$method,[object[]]$arguments) {
 $typ.GetMethod($method,$flags).Invoke($inst,$arguments)
 Wait-RenderedOutput
 if((Read-InternalValue '_loading').Visibility -ne 'Collapsed'){throw 'stale progress'}
}
function Save-Layout([string]$name) {
 $root=$inst.Content
 $root.Measure([Windows.Size]::new(1380,830))
 $root.Arrange([Windows.Rect]::new(0,0,1380,830))
 $root.UpdateLayout()
 $target=[Windows.Media.Imaging.RenderTargetBitmap]::new(1380,830,96,96,[Windows.Media.PixelFormats]::Pbgra32)
 $target.Render($root)
 $enc=New-Object Windows.Media.Imaging.PngBitmapEncoder
 $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($target))
 $file=[IO.File]::Create("$Scratch\$name.png")
 try{$enc.Save($file)}finally{$file.Dispose()}
}
function Flush-Layout {
 $frame=New-Object Windows.Threading.DispatcherFrame
 $null=[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,[Action]{$frame.Continue=$false})
 [Windows.Threading.Dispatcher]::PushFrame($frame)
 $inst.Content.UpdateLayout()
}
function Test-HistoryDrawer {
 $drawer=Read-InternalValue '_historyCard'
 $list=Read-InternalValue '_history'
 if(!($list -is [Windows.Controls.ListBox])){throw 'History uses popup'}
 $n=$list.Items.Count
 $start=$drawer.TranslatePoint([Windows.Point]::new(0,0),$inst.Content).Y
 $drawer.SetExpanded($true,$false)
 1..4|ForEach-Object {Flush-Layout}
 Save-Layout 'history'
 $end=$drawer.TranslatePoint([Windows.Point]::new(0,0),$inst.Content).Y
 if($start-$end -lt 100 -or $list.ActualHeight -lt 115 -or $list.ActualWidth -gt 330){throw "Drawer bounds $start $end list=$($list.ActualWidth)x$($list.ActualHeight)"}
 $row=$list.ItemContainerGenerator.ContainerFromIndex($list.SelectedIndex)
 if(!$row -or $row.TranslatePoint([Windows.Point]::new(0,0),$list).Y -ge $list.ActualHeight){throw 'Active row out of sight'}
 $inst.Content.Measure([Windows.Size]::new(1060,640))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1060,640))
 1..4|ForEach-Object {Flush-Layout}
 if($drawer.TranslatePoint([Windows.Point]::new(0,$drawer.ActualHeight),$inst.Content).Y -gt 640){throw 'Short layout overflow'}
 $drawer.SetExpanded($false,$false)
 Save-Layout 'closed'
 if($list.Items.Count -ne $n){throw 'Drawer caused renders'}
 "PASS inline history $n rows, top $start -> $end, selection and resize"
}
function Start-TestDrag($slider) {
 $event=[Windows.Controls.Primitives.DragStartedEventArgs]::new(0.0,0.0)
 $event.RoutedEvent=[Windows.Controls.Primitives.Thumb]::DragStartedEvent
 $slider.RaiseEvent($event)
 if((Read-InternalValue '_imgBefore').Visibility -ne 'Visible' -or (Read-InternalValue '_imgAfter').Visibility -ne 'Collapsed'){throw 'No original during drag'}
}
function Stop-TestDrag($slider) {
 $event=[Windows.Controls.Primitives.DragCompletedEventArgs]::new(20.0,0.0,$false)
 $event.RoutedEvent=[Windows.Controls.Primitives.Thumb]::DragCompletedEvent
 $slider.RaiseEvent($event)
}
if($Large){
 $Project=Join-Path $Scratch 'stress-300MP.starsoft'
 [StarSoftDesktop.ProjectIO]::Save((Join-Path $Scratch 'jobs\300'),$Project,[Threading.CancellationToken]::None)
 [StarSoftDesktop.AppPaths].GetField("DataRoot").SetValue($null,$Scratch)
 $timer=[Diagnostics.Stopwatch]::StartNew()
}
$path=(Resolve-Path $Project).Path
try{
 $typ.GetMethod("BeginOpenProject",$flags).Invoke($inst,@($path))
 if((Read-InternalValue '_loading').Visibility -ne 'Visible'){throw 'missing progress'}
 Save-Layout 'busy'
 Wait-RenderedOutput
 if(!(Read-InternalValue '_params').follow){throw 'Follow state was lost'}
 if($Large){
  $bmp=Read-InternalValue '_afterBmp'
  $source=Read-InternalValue '_source'
  if($bmp.PixelWidth -ge 20000 -or $source.Width -ne 20000 -or $source.Height -ne 15000){throw 'Wrong size'}
  "PASS project and preview $($bmp.PixelWidth)x$($bmp.PixelHeight) $($timer.Elapsed) $((Read-InternalValue '_lblCacheInfo').Text)"
  $before=(Read-InternalValue '_history').Items.Count
  $slider=Read-InternalValue '_slSat'
  $timer.Restart()
  Start-TestDrag $slider
  if(!(Read-InternalValue '_preSoftBmp') -or (Read-InternalValue '_imgBefore').Source -ne (Read-InternalValue '_preSoftBmp')){throw 'Missing pre-soft display'}
  $slider.Value=111
  Stop-TestDrag $slider
  Wait-RenderedOutput
  if((Read-InternalValue '_history').Items.Count -ne ($before+1)){throw 'History mismatch'}
  "PASS large slider $($timer.Elapsed) host peak $([int]((Get-Process -Id $PID).PeakWorkingSet64/1MB)) MiB"
  (Read-InternalValue '_historyCard').SetExpanded($true,$false)
  Save-Layout 'large-window'
  return
 }
 $typ.GetMethod('ApplyPreset',$flags).Invoke($inst,@(50,50,50,125,100,$false,2,$true))
 if(Read-InternalValue '_ready'){throw "Render lock failure"}
 Wait-RenderedOutput
 $job=Read-InternalValue '_jobDir'
 $quick=(Read-PreviewHash "$job\after.rgb").Hash
 Save-Layout 'quick'
 $device=(Read-InternalValue '_useGpu')
 "Detected $($device.Content)"
 $originalLabel=$device.Content
 $originalTip=$device.ToolTip
 $longName='Example GPU '+('Extreme ' * 10)+'X999'
 $typ.GetMethod('SetDeviceStatus',$flags).Invoke($inst,@([string]$longName,''))
 Save-Layout 'long-name'
 if(!$device.ToolTip.StartsWith($longName) -or $device.ActualWidth -gt 255){throw "Device label clipping $($device.ActualWidth)"}
 $device.Content=$originalLabel
 $device.ToolTip=$originalTip
 $sl=Read-InternalValue '_slSat'
 $pre=Read-InternalValue '_preSoftBmp'
 if(!$pre){throw 'Missing soft baseline'}
 $countBefore=(Read-InternalValue '_history').Items.Count
 $pan=$typ.GetMethod('BeginPan',$flags)
 $release=$typ.GetMethod('FinishPan',$flags)
 $timer=[Diagnostics.Stopwatch]::StartNew()
 for($i=0;$i -lt 50;$i++){
   $pan.Invoke($inst,@([Windows.Point]::new(20,20)))
   if((Read-InternalValue '_imgBefore').Source -ne $pre){throw 'Pan did not show pre-soft'}
   $release.Invoke($inst,$null)
   if((Read-InternalValue '_imgAfter').Visibility -ne 'Visible'){throw 'Pan did not restore'}
 }
 "PASS 50 pan pairs, $($timer.ElapsedMilliseconds)ms for event handlers only"
 if($countBefore -ne (Read-InternalValue '_history').Items.Count -or (Read-InternalValue '_isRendering')){throw 'Pan triggered render'}
 $typ.GetMethod('ShowPerformance',$flags).Invoke($inst,$null)
 Save-Layout 'performance'
 $sheet=(Read-InternalValue '_sheet').Children[0].Child
 $sheet.Children[1].IsChecked=$true
 $sheet.Children[4].Text=(Join-Path $dir 'scratch')
 $sheet.Children[7].Children[1].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
 if((Read-InternalValue '_sheet') -or ($env:STARSOFT_LOW_MEMORY -ne '1' -and ![StarSoftDesktop.AppPaths]::PreferLowMemory) -or [StarSoftDesktop.AppPaths]::JobsRoot -ne "$dir\scratch\StarSoftDesktop\jobs"){throw 'Performance settings failed'}
 [StarSoftDesktop.AppPaths]::PreferLowMemory=$false
 [StarSoftDesktop.AppPaths]::JobsRoot="$dir\JobsRoot"
 "PASS in-window scratch and memory settings"
 $typ.GetMethod('PromptOpenTiffPair',$flags).Invoke($inst,$null)
 Save-Layout 'file-sheet'
 $typ.GetMethod('CloseSheet',$flags).Invoke($inst,$null)
 if(Read-InternalValue '_sheet'){throw 'Sheet remained open'}
 $nr=(Read-InternalValue '_history').Items.Count
 Start-TestDrag $sl
 if((Read-InternalValue '_imgBefore').Source -ne $pre){throw 'Drag showed raw input'}
 foreach($sample in @(107,116,138,155)){$sl.Value=$sample}
 if((Read-InternalValue '_debounce').IsEnabled -or (Read-InternalValue '_isRendering') -or $typ.GetProperty("CanExport",$flags).GetValue($inst,$null)){throw 'Rendering or export during drag'}
 Save-Layout 'drag'
 Stop-TestDrag $sl
 if(!(Read-InternalValue '_isRendering') -or (Read-InternalValue '_imgAfter').Visibility -ne 'Collapsed'){throw 'Old result flashed on release'}
 Wait-RenderedOutput
 if((Read-InternalValue '_imgAfter').Visibility -ne 'Visible' -or (Read-InternalValue '_imgBefore').Visibility -ne 'Collapsed'){throw 'After not restored'}
 if((Read-InternalValue '_history').Items.Count -ne ($nr+1)){throw 'Intermediate history'}
 Save-Layout 'released'
 $typ.GetMethod('SetViewMode',$flags).Invoke($inst,@(2))
 Start-TestDrag $sl
 $sl.Value=100
 Stop-TestDrag $sl
 Wait-RenderedOutput
 if((Read-InternalValue '_splitLine').Visibility -ne 'Visible'){throw 'Lost split'}
 if((Read-PreviewHash "$job\after.rgb").Hash -ne $quick){throw 'Quick before/after drift'}
 $typ.GetMethod('SetViewMode',$flags).Invoke($inst,@(0))
 "PASS slider original, no debounce, release once, split, GPU name"
 Test-HistoryDrawer
 if($PreviewOnly){
    $beforeCount=(Read-InternalValue '_history').Items.Count
    Start-TestDrag $sl
    $sl.Value=120
    Stop-TestDrag $sl
    Start-TestDrag $sl
    $sl.Value=135
    Stop-TestDrag $sl
    Wait-RenderedOutput
    if((Read-InternalValue '_params').sat -ne 135 -or (Read-InternalValue '_imgAfter').Visibility -ne 'Visible'){throw 'Stale overlapping render'}
    if((Read-InternalValue '_history').Items.Count -ne $beforeCount+1){throw 'Discarded result in history'}
    "PASS latest drag wins"
    return
 }
 Run-Control 'SwitchMode' @($true)
 Save-Layout 'step1'
 if(!(Read-InternalValue '_useGpu').IsChecked){throw 'GPU is off'}
 "Accelerator "+(Read-InternalValue '_useGpu').Content
 $sections=Read-InternalValue '_sections'
 if($sections['levels'].Visibility -ne 'Visible'){throw 'Galaxy mask controls hidden in auto mode'}
 $typ.GetMethod('SetCurveMode',$flags).Invoke($inst,@([int]1))
 Wait-RenderedOutput
 $plot=Read-InternalValue '_plot'
 if($plot.Width -ne $plot.Height){throw "Curve box not 1:1 square: $($plot.Width)x$($plot.Height)"}
 $typ.GetMethod('SetAcrPointForTest',$flags).Invoke($inst,@(96,48))
 $typ.GetMethod('CommitCurve',$flags).Invoke($inst,$null)
 Wait-RenderedOutput
 if((Read-InternalValue '_imgAfter').Visibility -ne 'Visible'){throw 'After curve not restored'}
 $inC=(Read-InternalValue '_params').inCurve
 if($null -eq $inC -or $inC.Length -ne 3 -or $inC[1][0] -ne 96 -or $inC[1][1] -ne 48){throw 'ACR curve point not applied'}
 $knobs=Read-InternalValue '_knobs'
 if($knobs['inner'].IsEnabled -or !$knobs['outer'].IsEnabled){throw 'Custom curve and slider were not mutually exclusive'}
 (Read-InternalValue '_historyCard').SetExpanded($false,$false)
 (Read-InternalValue '_inspector').ScrollToEnd(); Flush-Layout
 Save-Layout 'curve'
 $typ.GetField('_region',$flags).SetValue($inst,[int]1)
 $typ.GetMethod('DrawCurve',$flags).Invoke($inst,$null)
 $current=Read-InternalValue '_params'
 if(!$current.manual -or $current.step -ne 1){throw 'manual mode'}
 $outer=$knobs['outer']
 if($outer.Maximum -lt 200){throw 'Shrink strength max below 200'}
 Start-TestDrag $outer
 $outer.Value=155
 Stop-TestDrag $outer
 if($typ.GetProperty("CanExport",$flags).GetValue($inst,$null)){throw "Debounce export race"}
 Wait-RenderedOutput
 Run-Control 'InspectMask' @(1)
 Save-Layout 'zone'
 Run-Control 'GoToStep' @(2)
 $opSl=$knobs['opacity']
 Start-TestDrag $opSl
 if((Read-InternalValue '_imgBefore').Source -ne (Read-InternalValue '_preBoostBmp')){throw 'Step 2 drag did not show pre-boost comparison'}
 if(!(Read-InternalValue '_dragHint').Text.StartsWith('强化前')){throw 'Step 2 drag hint wrong'}
 Stop-TestDrag $opSl
 Save-Layout 'step2'
 Run-Control 'GoToStep' @(3)
 Run-Control 'SetGrade' @(3,$false)
 Save-Layout 'step3'
 if($current.detail['amount'] -ne 480 -or $current.detail['outer'] -ne 155){throw 'grade or controls'}
 $manual=(Read-PreviewHash "$job\after.rgb").Hash
 if($quick -eq $manual){throw 'manual did not change result'}
 Test-HistoryDrawer
 $record=(Read-InternalValue '_history').SelectedIndex
 Run-Control 'SwitchMode' @($false)
 if((Read-PreviewHash "$job\after.rgb").Hash -ne $quick){throw 'quick changed'}
 (Read-InternalValue '_historyCard').SetExpanded($true,$false)
 (Read-InternalValue '_history').SelectedIndex=$record
 Wait-RenderedOutput
 if((Read-PreviewHash "$job\after.rgb").Hash -ne $manual -or !$current.manual){throw 'recall failed'}
 $copy=Join-Path $dir 'manual.starsoft'
 [StarSoftDesktop.ProjectIO]::Save($job,$copy,[Threading.CancellationToken]::None)
 $typ.GetMethod("BeginOpenProject",$flags).Invoke($inst,@([string]$copy))
 Wait-RenderedOutput
 $job=Read-InternalValue '_jobDir'
 $reC=(Read-InternalValue '_params').inCurve
 if((Read-PreviewHash "$job\after.rgb").Hash -ne $manual -or !$current.manual -or $current.step -ne 3 -or $current.detail['amount'] -ne 480 -or $null -eq $reC -or $reC[1][1] -ne 48){throw 'project failed'}
 "PASS full project, quick, step 1-3, 200% shrink, 1:1 ACR curve, pre-boost compare, grade 4, masks, reopen $copy"
}finally{$typ.GetMethod("ShutdownSession",$flags).Invoke($inst,$null)}

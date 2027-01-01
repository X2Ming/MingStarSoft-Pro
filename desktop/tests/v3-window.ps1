# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='',[switch]$Harness)
$ErrorActionPreference="Stop"
$fw="C:\Windows\Microsoft.NET\Framework64\v4.0.30319"
foreach($lib in @('WPF\WindowsBase','WPF\PresentationCore','WPF\PresentationFramework','System.Web.Extensions','System.IO.Compression')){Add-Type -Path "$fw\$lib.dll"}
$dist=(Resolve-Path "$PSScriptRoot\..\dist").Path
$asm=[Reflection.Assembly]::LoadFrom("$dist\MingStarSoftDesktop.exe")
$dir=Join-Path $Scratch ('selection-ui-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -Path $dir -ItemType Directory
[StarSoftDesktop.AppPaths].GetField("BaseDir").SetValue($null,$dist)
foreach($slot in @("DataRoot","JobsRoot","CatalogRoot")){
 [StarSoftDesktop.AppPaths].GetField($slot).SetValue($null,"$dir\$slot")
}
$typ=$asm.GetType("StarSoftDesktop.MainWindow")
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$real=!!$Project
if(!$Project){
 $fixture=(Get-ChildItem -Path "$Scratch\manual-*\jobs\sample" -Directory | Select-Object -First 1).FullName
 if(!$fixture){throw 'Run manual.cjs <scratch> first'}
 $Project="$dir\test.starsoft"
 [StarSoftDesktop.ProjectIO]::Save($fixture,$Project,[Threading.CancellationToken]::None)
}
$inst=New-Object StarSoftDesktop.MainWindow
[Threading.SynchronizationContext]::SetSynchronizationContext((New-Object Windows.Threading.DispatcherSynchronizationContext))
function Read-StateField([string]$field){return $typ.GetField($field,$flags).GetValue($inst)}
function Invoke-TestMethod([string]$method,[object[]]$arguments=$null){$typ.GetMethod($method,$flags).Invoke($inst,$arguments)}
function Get-PreviewDigest([string]$file) {
 $digest=[Security.Cryptography.SHA256]::Create()
 $stream=[IO.File]::OpenRead($file)
 try{return [BitConverter]::ToString($digest.ComputeHash($stream))}finally{$stream.Dispose();$digest.Dispose()}
}
function Update-UiQueue {
 $frame=New-Object Windows.Threading.DispatcherFrame
 $null=[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,[Action]{$frame.Continue=$false})
 [Windows.Threading.Dispatcher]::PushFrame($frame)
 $inst.Content.UpdateLayout()
}
function Wait-Frame([int]$Timeout=240) {
 $watch=[Diagnostics.Stopwatch]::StartNew()
 do{
  Update-UiQueue
  Start-Sleep -Milliseconds 40
  if((Read-StateField '_sheet') -or $watch.Elapsed.TotalSeconds -gt $Timeout){throw ("Unexpected state "+(Read-StateField '_lblStatus').Text)}
 }while(!(Read-StateField '_ready') -or (Read-StateField '_isRendering'))
 $p=Read-StateField '_params'
 "ready step=$($p.step) states=$((Read-StateField '_history').Items.Count) waitMs=$($watch.ElapsedMilliseconds) $((Read-StateField '_lastPreviewTiming'))"
}
function Save-StageScreen([string]$name){
 $root=$inst.Content
 $root.Measure([Windows.Size]::new(1450,922))
 $root.Arrange([Windows.Rect]::new(0,0,1450,922))
 Update-UiQueue
 $target=[Windows.Media.Imaging.RenderTargetBitmap]::new(1450,922,96,96,[Windows.Media.PixelFormats]::Pbgra32)
 $target.Render($root)
 $enc=New-Object Windows.Media.Imaging.PngBitmapEncoder
 $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($target))
 $file=[IO.File]::Create("$dir\$name.png")
 try{$enc.Save($file)}finally{$file.Dispose()}
}
function Get-ExportDigest([int]$Timeout=180) {
 $cmd=New-Object 'System.Collections.Generic.Dictionary[string,object]'
 $cmd.Add('cmd','tiff')
 $request=(Read-StateField '_worker').SendAsync($cmd)
 $timer=[Diagnostics.Stopwatch]::StartNew()
 while(!$request.IsCompleted){
  if($timer.Elapsed.TotalSeconds -gt $Timeout){throw 'Export timeout'}
  Update-UiQueue; Start-Sleep -Milliseconds 18
 }
 $r=$request.GetAwaiter().GetResult()
 if($r['kind'] -ne 'tiff'){throw 'TIFF not completed'}
 return Get-PreviewDigest ((Read-StateField '_jobDir')+'\composite.u16')
}
function Test-LocalOutput([string]$name='reopened.tif') {
 $info=Read-StateField '_source'
 $cta=Read-StateField '_btnWritePs'
 if($info.FromPhotoshop -or !$cta.IsEnabled -or $cta.Content -notlike '*PS*' -or !(Read-StateField '_btnExportTiff').IsEnabled){
  throw 'Local project needs Photoshop export on the toolbar and TIFF export in the file menu'
 }
 # Capture the request sent by the real toolbar click. Use Node as a stand-in for Photoshop.
 $psBridge=Read-StateField '_ps'
 $savedExe=$psBridge.PhotoshopExe
 $base=[StarSoftDesktop.AppPaths].GetField('BaseDir')
 $stub=[IO.Directory]::CreateDirectory("$dir\host-stub").FullName
 [IO.File]::WriteAllText("$stub\ps-preamble.js",'')
 [IO.File]::WriteAllText("$stub\photoshop.js",@'
const fs=require('fs'),{dir,id,action}=DESKTOP_REQUEST;
fs.writeFileSync(dir+'/action.txt',action);
fs.writeFileSync(dir+'/reply-'+id+'.json',JSON.stringify({ok:true,result:{}}));
'@)
 $job=Read-StateField '_jobDir'
 try{
  $base.SetValue($null,[string]$stub)
  $psBridge.PhotoshopExe=(Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
  $cta.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
  $timer=[Diagnostics.Stopwatch]::StartNew()
  while(Read-StateField '_isBusyIo'){
   if($timer.Elapsed.TotalSeconds -gt 180){throw 'PS request timeout'}
   Update-UiQueue; Start-Sleep -Milliseconds 18
  }
  if((Read-StateField '_sheet') -or [IO.File]::ReadAllText("$job\action.txt") -ne 'new'){throw 'Local output must create a new Photoshop document'}
  $plan=[IO.File]::ReadAllText("$job\output.json") | ConvertFrom-Json
  if([bool]$plan.photo -ne ($info.Mode -eq 'photo')){throw 'Wrong PS output format'}
  "PASS toolbar -> new Photoshop document ($($info.Mode))"
 }finally{
  $base.SetValue($null,[string]$dist)
  $psBridge.PhotoshopExe=$savedExe
 }
 $target=Join-Path $dir $name
 $request=Invoke-TestMethod 'ExportTiffAsync' @([string]$target,[Threading.CancellationToken]::None)
 $timer=[Diagnostics.Stopwatch]::StartNew()
 while(!$request.IsCompleted){
  if($timer.Elapsed.TotalSeconds -gt 180){throw 'TIFF export timeout'}
  Update-UiQueue; Start-Sleep -Milliseconds 18
 }
 $null=$request.GetAwaiter().GetResult()
 $stream=[IO.File]::OpenRead($target)
 try{
  $frame=[Windows.Media.Imaging.TiffBitmapDecoder]::new($stream,[Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,[Windows.Media.Imaging.BitmapCacheOption]::OnDemand).Frames[0]
  if($frame.PixelWidth -ne $info.Width -or $frame.PixelHeight -ne $info.Height -or $frame.Format.BitsPerPixel -ne 48 -or !$frame.ColorContexts.Count){
   throw 'TIFF dimensions, precision or embedded profile lost'
  }
  "PASS reopened RGB16 with ICC $($frame.PixelWidth)x$($frame.PixelHeight) $target"
 }finally{$stream.Dispose()}
}
if($Harness){return}
try {
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
 Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 Invoke-TestMethod 'FitViewport'
 $point=if($real){Invoke-TestMethod 'PickStar' @([double]3658.88,[double]1761.71,[double]25)}else{
  $first=(Read-StateField '_brightStars')[0]
  Invoke-TestMethod 'PickStar' @(($first.X+.5),($first.Y+.5),[double]25)
 }
 if(!$point){throw 'Star picker failed'}
 Invoke-TestMethod 'SetManualStar' @($point,3)
 Wait-Frame
 $p=Read-StateField '_params'
 $m=$p.localMasks[-1]
 if($m.include.Count -ne 1 -or $m.source -ne 'only' -or $m.polarity -ne 'replace' -or $m.anchor -ne $point.Key){throw 'Single pin lost'}
 $radius=Read-StateField '_upSlSize'
 if(!(Invoke-TestMethod 'SetTypedValue' @($radius,'0.35%',[int]1))){throw 'small radius should be accepted'}
 Wait-Frame
 $m=(Read-StateField '_params').localMasks[-1]
 if([math]::Abs([math]::Max($m.rx,$m.ry)-.0035) -gt 1e-8 -or (Read-StateField '_upValSize').Text.Replace(',','.') -ne '0.35%'){throw 'wrong point radius'}
 (Read-StateField '_upSlAmt').Value=480
 (Read-StateField '_upSlRange').Value=158
 (Read-StateField '_upSlSwell').Value=160
 Wait-Frame
 $m=(Read-StateField '_params').localMasks[-1]
 $hits=Read-StateField '_marks'
 if($hits[$m.id].Length -ne 5){throw "Wrong star count $($m.id)"}
 (Read-StateField '_step3Params').SetExpanded($false,$false)
 (Read-StateField '_inspector').ScrollToTop()
 Update-UiQueue
 Save-StageScreen 'replace'
 $typ.GetField('_showStarHits',$flags).SetValue($inst,$true)
 Invoke-TestMethod 'DrawUPointOverlay'
 if((Read-StateField '_starMarks').Visibility -ne 'Visible'){throw 'M overlay hidden'}
 Save-StageScreen 'weights'
 $typ.GetField('_showStarHits',$flags).SetValue($inst,$false)
 Invoke-TestMethod 'DrawUPointOverlay'
 if((Read-StateField '_starMarks').Visibility -ne 'Collapsed'){throw 'M overlay leaked'}
 Invoke-TestMethod 'DuplicateActiveUPoint';Wait-Frame
 $p=Read-StateField '_params'
 $p.localMasks[-1].group='linked';$p.localMasks[-2].group='linked'
 (Read-StateField '_upSlOp').Value=56;Wait-Frame
 if((Read-StateField '_params').localMasks[-2].op -ne 56){throw 'Group did not propagate'}
 Invoke-TestMethod 'GoToStep' @(2);Wait-Frame
 Invoke-TestMethod 'SetManualStar' @($point,3);Wait-Frame
 $p=Read-StateField '_params'
 if($p.boostMasks.Count -ne 1 -or $p.localMasks.Count -lt 2){throw 'Step isolation'}
 (Read-StateField '_step2Params').SetExpanded($false,$false)
 Save-StageScreen 'boost'
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 if(!$real){
  $line=$inst.AddUPointAt('line',.44,.61);Wait-Frame
  (Read-StateField '_upSlGap').Value=19
  (Read-StateField '_upSlWarmth').Value=37
  (Read-StateField '_upSlHue').Value=-24
  Wait-Frame
  $id=$line.id
  $point2=$inst.AddUPointAt('point',.83,.28);Wait-Frame
  $id2=$point2.id
  $line2=$inst.AddUPointAt('line',.26,.25);Wait-Frame
  (Read-StateField '_upSlGap').Value=32;Wait-Frame
  $list=(Read-StateField '_params').localMasks
  if($list.Count -lt 5 -or $list[-3].id -ne $id -or $list[-2].id -ne $id2 -or $list[-1].gap -ne .32 -or $list[-3].gap -ne .19){throw 'Mixed-list edits overwrote earlier objects'}
  Save-StageScreen 'mixed'
  Invoke-TestMethod 'RemoveUPointById' @($id2);Wait-Frame
  Invoke-TestMethod 'GoToStep' @(1);Wait-Frame
  (Read-StateField '_checks')['graded'].SetChecked($true,$false,$true)
  (Read-StateField '_knobs')['magFine'].Value=119
  Wait-Frame
  Save-StageScreen 'graded'
  Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
  (Read-StateField '_knobs')['rescue'].Value=63
  (Read-StateField '_knobs')['colorBlend'].Value=87
  Wait-Frame
 }
 $job=Read-StateField '_jobDir'
 $saved="$dir\reopen.starsoft"
 $hash=(Get-PreviewDigest "$job\after.rgb")
 $divisor=Read-StateField '_divisor'
 $export=Get-ExportDigest
 [StarSoftDesktop.ProjectIO]::Save($job,$saved,[Threading.CancellationToken]::None)
 if($env:STARSOFT_REOPEN_LOW_TEST -eq '1'){$env:STARSOFT_LOW_MEMORY='1'}
 Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame
 $p=Read-StateField '_params';$job=Read-StateField '_jobDir'
 if(!$real){
  if($p.localMasks[-2].id -ne $id -or $p.localMasks[-2].warmth -ne 37 -or $p.localMasks[-2].hue -ne -24 -or $p.localMasks[-1].gap -ne .32){throw 'Multiple control lines changed after reopening'}
  if($p.detail['graded'] -ne 1 -or $p.detail['magFine'] -ne 119 -or $p.detail['rescue'] -ne 63 -or $p.detail['colorBlend'] -ne 87){throw 'Five-band/colour controls lost'}
  "PASS mixed points/lines, independent parameters, delete, colour and five-band UI"
 }
 if($p.boostMasks[0].anchor -ne $point.Key -or @($p.localMasks | Where-Object {$_.group -eq 'linked'}).Count -lt 2){throw 'v3 object recall failed'}
 $endDivisor=Read-StateField '_divisor'
 if($endDivisor -eq $divisor -and (Get-PreviewDigest "$job\after.rgb") -ne $hash){throw 'same-scale preview mismatch'}
 if((Get-ExportDigest) -ne $export){throw 'RGB16 reload failed'}
 "PASS RGB16 source before/after $export, display divisor $divisor -> $endDivisor" 
 "PASS WPF single-star replacement, overlay, linked controls, isolated boost, exact v3 reopen $saved"
}finally{Invoke-TestMethod 'ShutdownSession'}

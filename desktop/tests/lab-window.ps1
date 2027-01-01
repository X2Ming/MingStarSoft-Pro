# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
param(
 [Parameter(Mandatory=$true)][string]$Scratch,
 [Parameter(Mandatory=$true)][string]$Tiff,
 [switch]$PreviewOnly,[switch]$Cpu,[switch]$Three,
 [switch]$CheckOriginal,[switch]$SkipPreview,[switch]$IncludeCancel,[switch]$Screen
)
$ErrorActionPreference="Stop"
$Tiff=(Resolve-Path -LiteralPath $Tiff).Path
$null=New-Item -ItemType Directory -Force -Path $Scratch
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Tiff -Harness
$script:report=[ordered]@{dir=$dir;file=[IO.Path]::GetFileName($Tiff);steps=@()}
function Note([string]$stage,$info) {
 $script:report.steps+=@([ordered]@{stage=$stage;info=$info;when=[DateTime]::Now.ToString("o")})
 $script:report|ConvertTo-Json -Depth 8 | Set-Content "$Scratch\lab.json" -Encoding utf8
 Write-Host $stage ($info|ConvertTo-Json -Compress -Depth 3)
}
function Assert-Lab([bool]$value,[string]$what){if(!$value){throw ("Lab assertion failed · "+$what)}}
function LabField([string]$field){return $window.GetType().GetField($field,$flags).GetValue($window)}
function LabInvoke([string]$method,[object[]]$params=$null){$window.GetType().GetMethod($method,$flags).Invoke($window,$params)}
function Paint([string]$name,[int]$w=1180,[int]$h=804){
 $box=$window.Content
 $box.Measure([Windows.Size]::new($w,$h))
 $box.Arrange([Windows.Rect]::new(0,0,$w,$h))
 $box.UpdateLayout(); Update-UiQueue
 if(!$name){return}
 $img=[Windows.Media.Imaging.RenderTargetBitmap]::new($w,$h,96,96,[Windows.Media.PixelFormats]::Pbgra32)
 $img.Render($box)
 $encoder=New-Object Windows.Media.Imaging.PngBitmapEncoder
 $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($img))
 $out=[IO.File]::Create("$Scratch\$name.png")
 try{$encoder.Save($out)}finally{$out.Dispose()}
}
function Await-Lab($task,[string]$name,[int]$cancelAfter=0) {
 $timer=[Diagnostics.Stopwatch]::StartNew();$poll=-10;$peak=0;$gpu=0;$last=''
 while(!$task.IsCompleted) {
  Update-UiQueue
  if($timer.Elapsed.TotalSeconds -gt 21600){throw "Timeout $name"}
  if($cancelAfter -and $timer.ElapsedMilliseconds -gt $cancelAfter){LabInvoke 'Cancel';$cancelAfter=0}
  if($timer.Elapsed.TotalSeconds-$poll -gt .4){
   $poll=$timer.Elapsed.TotalSeconds
   $line=(LabField 'status').Text
   if($last -ne $line){[IO.File]::AppendAllText("$Scratch\progress.log",("$name "+$line+[Environment]::NewLine));$last=$line}
   $peak=[Math]::Max([long]$peak,[Diagnostics.Process]::GetCurrentProcess().WorkingSet64)
   foreach($proc in @(Get-Process -Name python -ErrorAction SilentlyContinue)) {
    if($proc.Path -like '*\Lab\InDeBackend\runtime\python.exe'){$gpu=[Math]::Max([long]$gpu,$proc.PeakWorkingSet64)}
   }
  }
  Start-Sleep -Milliseconds 25
 }
 $task.GetAwaiter().GetResult()|Out-Null;Update-UiQueue
 $msg=(LabField 'status').Text
 Note $name @{ms=$timer.ElapsedMilliseconds;msg=$msg;uiSampleMiB=[math]::Round($peak/1MB,1);maxActivePythonMiB=[math]::Round($gpu/1MB,1)}
 if((LabField 'status').Foreground.ToString() -eq '#FFFFA4AA'){throw $msg}
}
$window=$null
try{
 $inst.Content.Measure([Windows.Size]::new(1450,922));$inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Save-StageScreen 'entry'
 $window=[StarSoftDesktop.MainWindow+LabWindow]::new($inst,$null,$false)
 Note 'new' @{version=$asm.GetName().Version.ToString();backend=([StarSoftDesktop.LabEngine]::Backend())}
 Paint 'empty'
 Await-Lab ($window.LoadInput($Tiff,$false)) 'read'
 $s=LabField 'source';$job=LabField 'job'
 Assert-Lab ($s.Width -gt 0 -and $s.IccBytes.Length -gt 0) 'single TIFF profile'
 if($CheckOriginal){
  $pair=Join-Path $Scratch 'current-pair'
  $copy=Join-Path $Scratch 'current-read'
  [IO.Directory]::CreateDirectory($pair)|Out-Null
  [IO.Directory]::CreateDirectory($copy)|Out-Null
  foreach($part in Get-ChildItem -LiteralPath $job -Filter 'lab-src-*.bin'){
   Copy-Item -LiteralPath $part.FullName -Destination (Join-Path $pair ($part.Name.Replace('lab-src-','in-')))
  }
  $old=$s.Mode
  try {
   $s.Mode='pair'
   $orig=[StarSoftDesktop.LabEngine]::CopyOriginal($copy,$pair,$s,[Threading.CancellationToken]::None)
   Assert-Lab ($orig.InputPath -eq $s.InputPath -and $orig.Profile -eq $s.Profile -and !$orig.FromPhotoshop) 'snapshot metadata'
   foreach($part in Get-ChildItem -LiteralPath $job -Filter 'lab-src-*.bin'){
    $new=Join-Path $copy $part.Name
    Assert-Lab ((Get-FileHash -LiteralPath $part.FullName).Hash -eq (Get-FileHash -LiteralPath $new).Hash) 'snapshot image'
   }
   Note 'copyOriginal' $true
  }finally{$s.Mode=$old}
 }
 $window.SetRoi(3659,1762)
 if($Cpu){(LabField 'cpu').SetChecked($true,$false,$true)}
 if($Three){(LabField 'noise').SetChecked($true,$false,$true)}
 if($Screen){(LabField 'screen').SetChecked($true,$false,$true)}
 Paint 'position'
 Paint 'compact' 942 626
 Paint ''
 Assert-Lab (!(LabField 'export').IsEnabled -and !(LabField 'edit').IsEnabled) 'no output before inference'
 if($IncludeCancel){
  Await-Lab ($window.RunLab($true)) 'cancel' 1600
  Assert-Lab ((LabField 'status').Text -match '取消' -and !(LabField 'busy')) 'cancellation'
  Assert-Lab (@(Get-ChildItem $job -Filter 'lab-result-*').Count -eq 0) 'clean incomplete workdir'
 }
 if(!$SkipPreview){
  Await-Lab ($window.RunLab($false)) 'preview'
  Paint 'before-after'; $p=LabField 'output'
  Assert-Lab (!$p.Full -and $p.Rect.Width -le 512 -and (LabField 'plane') -eq 'bg') 'local preview'
  Assert-Lab (!(LabField 'export').IsEnabled -and !(LabField 'edit').IsEnabled) 'limited preview'
  foreach($mode in $p.Options.Outputs()) {
   Await-Lab ($window.ChangeView($mode,$true)) ("show-"+$mode)
   Assert-Lab ((LabField 'plane') -eq $mode) $mode
  }
  (LabField 'ss').Value=36
  Assert-Lab ((LabField 'hint').Text -match '参数已更改') 'stale output'
  (LabField 'ss').Value=35
  $window.ShowMap();$window.SetRoi(0,0);$rx=LabField 'roi'
  Assert-Lab ($rx.X -eq 0 -and $rx.Y -eq 0) 'corner ROI'
  $window.SetRoi(3659,1762)
 }
 if(!$PreviewOnly){
  Await-Lab ($window.RunLab($true)) 'full'
  Paint 'whole';$result=LabField 'output'
  Assert-Lab ($result.Full -and (LabField 'export').IsEnabled -and (LabField 'edit').IsEnabled) 'all outputs'
  Copy-Item -LiteralPath "$($result.Folder)\result.json" -Destination "$Scratch\result.json"
  (LabField 'sn').Value=29
  Assert-Lab (!(LabField 'export').IsEnabled -and !(LabField 'edit').IsEnabled) 'changed full result'
  (LabField 'sn').Value=25
  $window.ShowMap();$window.SetRoi(3659,1762)
  Await-Lab ($window.RunLab($false)) 'inspect-full'
  Assert-Lab ((LabField 'output').Folder -eq $result.Folder) 'reuse full result'
  foreach($mode in $result.Options.Outputs()) {
   Await-Lab ($window.ChangeView($mode,$true)) ("inspect-"+$mode)
   Paint ("plane-"+$mode)
   Await-Lab ($window.Export("$Scratch\$mode.tif")) ("export-"+$mode)
   Assert-Lab ((Get-Item "$Scratch\$mode.tif").Length -gt $s.Width*$s.Height*6) '16bit file'
  }
  Await-Lab ($window.EnterEditor()) 'stage'
  $path=$window.PreparedJob
  Assert-Lab ($path -and (Test-Path "$path\source.json")) 'staged v3'
  $meta=Get-Content "$path\source.json" -Encoding utf8 -Raw |ConvertFrom-Json
  Assert-Lab ($meta.mode -eq 'stars' -and $meta.lab.params.conv -and $meta.screen -eq [bool]$Screen) 'lab recipe'
  Invoke-TestMethod 'OpenLabResult' @($path,$window.EditorSource)
  Wait-Frame 1500
  Save-StageScreen 'step-1'
  Assert-Lab ((Read-StateField '_params').step -eq 1 -and (Read-StateField '_params').manual) 'manual step 1'
  foreach($i in @(2,3)){Invoke-TestMethod 'GoToStep' @($i);Wait-Frame 1500; Save-StageScreen ("step-"+$i)}
  $hash=Get-ExportDigest 1200
  $target="$Scratch\Lab.starsoft"
  [StarSoftDesktop.ProjectIO]::Save($path,$target,[Threading.CancellationToken]::None)
  [StarSoftDesktop.TiffIO]::WriteChecked("$path\composite.u16","$Scratch\edited.tif",$s.Width,$s.Height,$s.Dpi,$s.IccBytes,[Threading.CancellationToken]::None)
  Note 'editor' @{hash=$hash;bytes=(Get-Item $target).Length;states=(Read-StateField '_history').Items.Count}
  Invoke-TestMethod 'BeginOpenProject' @($target)
  Wait-Frame 1500
  $again=Get-ExportDigest 1200
  Assert-Lab ($hash -eq $again) 'v3 reopen RGB16'
  Note 'reopen' @{hash=$again;step=(Read-StateField '_params').step}
 }
 Note 'passed' $true
} catch {Write-Host $_.ScriptStackTrace;Write-Host $_.Exception.ToString();throw}
finally {
 if($window){$window.Close()}
 Invoke-TestMethod 'ShutdownSession'
 Update-UiQueue
 $inst.Close()
}
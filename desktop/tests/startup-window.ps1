# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Windows PowerShell -STA. No Photoshop calls or reads of the user's workspace.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework
$asm=[Reflection.Assembly]::LoadFrom((Resolve-Path "$PSScriptRoot\..\dist\MingStarSoftDesktop.exe"))
$private=[Reflection.BindingFlags]'NonPublic,Instance'
$introType=$asm.GetType('StarSoftDesktop.StartupIntro')
$turns=$introType.GetMethod('Turns',[Reflection.BindingFlags]'NonPublic,Static')
$lap=@(0); $previous=0; $lastSpeed=0
for($i=0;$i -le 120;$i++){
    $angle=$turns.Invoke($null,@([double]($i/60)))
    $speed=$angle-$previous
    if($speed -lt 0 -or $speed -gt .071){throw "Unexpected spin at frame $i"}
    if($i -ge 27 -and $speed -gt $lastSpeed+.000001){throw "Brake jerk at frame $i"}
    $lastSpeed=$speed
    if($angle -ge $lap.Count){$lap+=$i}
    $previous=$angle
}
if($previous -ne 4 -or $lap.Count -ne 5 -or $lap[4] -ne 120 -or $lap[4]-$lap[3] -lt 48 -or
    $lap[3]-$lap[2] -le $lap[2]-$lap[1]){
    throw "Incorrect four-turn coast: $lap"
}
"PASS four turns, 60 Hz crossings $lap"

$oldData=$env:STARSOFT_DATA_ROOT
$oldLow=$env:STARSOFT_LOW_MEMORY
$env:STARSOFT_DATA_ROOT=Join-Path $env:TEMP ('msf-startup-'+[Guid]::NewGuid().ToString('N'))
function Read-Control($name){$win.GetType().GetField($name,$private).GetValue($win)}
function Invoke-WindowMethod($name,$values=@()){$win.GetType().GetMethod($name,$private).Invoke($win,$values)}
function Assert-Idle {
    if((Read-Control '_intro') -or (Read-Control '_welcomeIcon').Opacity -ne 1 -or
       !(Read-Control '_welcomeIcon').RenderTransform.Value.IsIdentity -or
       (Read-Control '_welcomeCopy').Opacity -ne 1){throw 'Intro leaked into editor'}
}
function Test-InkTransition {
    $ink=$introType.GetField('inkSurface',$private).GetValue($intro)
    $map=$ink.GetType().GetField('Map',$private).GetValue($ink)
    $n=$map.PixelWidth
    $pixels=New-Object byte[] ($n*$n*4)
    $counts=@()
    foreach($t in @(2.0,2.34,2.59,2.80,3.05,3.22)){
        $introType.GetMethod('Pose',$private).Invoke($intro,@($t))
        $map.CopyPixels($pixels,$n*4,0)
        $dark=0
        for($i=0;$i -lt $pixels.Length;$i+=44){
            if($pixels[$i+2] -lt 95){$dark++}
        }
        if($counts.Count -gt 0 -and $dark -le $counts[-1]){throw "Ink stopped spreading at $t"}
        $counts+=$dark
    }
    if($counts[0] -ne 0 -or $counts[-1] -ne [math]::Ceiling($pixels.Length/44)){throw 'Incomplete ink coverage'}
    if($introType.GetField('yaw',$private).GetValue($intro).Angle -ne 1440 -or
       $introType.GetField('eyeColor',$private).GetValue($intro).Color.R -ne 255){throw 'Face not aligned'}
    "PASS ink coverage samples $counts and white eyes on front-facing mark"
}
function Test-LiquidSkip {
    $active=Read-Control '_intro'
    if(!$active -or !$introType.GetField('skipClock',$private).GetValue($active).IsRunning){throw 'Missed skip'}
    $step=$introType.GetMethod('LiquidSkip',$private)
    $from=$introType.GetField('skipFrom',$private).GetValue($active)
    $mark=$introType.GetField('icon',$private).GetValue($active)
    $body=$introType.GetField('body',$private).GetValue($active)
    $original=$introType.GetField('starShape',$private).GetValue($active)
    $initial=$active.Opacity
    $flat=$mark.Opacity
    $duration=[math]::Min(.30,5-$from)
    for($n=0;$n -le 18;$n++){
        $go=$step.Invoke($active,@([double]($duration*($n/18.0))))
        if($go -ne ($n -lt 18)){throw "Wrong skip length at $from / $n"}
        if($mark.Opacity -lt $flat -or $active.Opacity -gt $initial+.00001){throw 'Reversed transition'}
        if(!$n -and [math]::Abs($active.Opacity-$initial) -gt .001){throw 'Jumped on click'}
        if($from -lt 2.4 -and $n -eq 4){
            if($body.Geometry.Bounds.SizeX -gt 350 -or $active.Opacity -lt .99){throw 'Star did not gather into a solid droplet'}
            $introType.GetMethod('Skip',$private).Invoke($active,@())
        }
        if($from -gt 3.78 -and $body.Geometry -ne $original){throw 'Reopened a finished icon'}
        $flat=$mark.Opacity
    }
    if($mark.Opacity -ne 1 -or $mark.RenderTransform.Value.M11 -ne 1 -or $body.Geometry -ne $original){throw 'Missing final icon'}
    if($introType.GetField('FromPhotoshop',$private).GetValue($active) -and $active.Opacity -gt .001){throw 'PS loader still blocked'}
    Invoke-WindowMethod StopIntro
    Assert-Idle
}
try {
    $win=New-Object StarSoftDesktop.MainWindow
    $env:STARSOFT_LOW_MEMORY='1'
    $win.HandleStartupArgs(@())
    Assert-Idle
    $env:STARSOFT_LOW_MEMORY='0'
    "PASS static fallback"
    $canPlay=$win.GetType().GetMethod('AllowIntro',[Reflection.BindingFlags]'NonPublic,Static').Invoke($null,@())
    if($canPlay){
        $win.HandleStartupArgs(@())
        $intro=Read-Control '_intro'
        if(!$intro -or $intro.IsHitTestVisible -or !(Read-Control '_labStart').IsEnabled -or !(Read-Control '_photoStart').IsEnabled){
            throw 'Start buttons blocked'
        }
        $anchor=Read-Control '_welcomeIcon'
        $icon=$introType.GetField('icon',$private).GetValue($intro)
        $original=$anchor.Source
        foreach($size in @(@(1080,680),@(1400,870),@(1920,1080))){
            $win.Content.Measure([Windows.Size]::new($size[0],$size[1]))
            $win.Content.Arrange([Windows.Rect]::new(0,0,$size[0],$size[1]))
            $lastEdge=[double]::PositiveInfinity
            $lastStep=[double]::PositiveInfinity
            $copy=Read-Control '_welcomeCopy'
            foreach($t in (@(0.0,.63,1.32,1.44) + @(120..300 | ForEach-Object { $_/60.0 }))){
                $introType.GetMethod('Pose',$private).Invoke($intro,@($t))
                $win.Content.UpdateLayout()
                $edge=$icon.Width*$icon.RenderTransform.Value.M11
                $step=$lastEdge-$edge
                if($step -lt 0 -or $edge -lt $icon.Width){throw "Icon reversed at $t"}
                if($t -ge 3.75 -and $step -gt $lastStep+.0001){throw "Dock accelerated at $t"}
                if($t -eq 4.4 -and $edge -le $icon.Width+5){throw 'Icon settled too early'}
                if($t -lt 3.09 -and $icon.Opacity -gt 0){throw 'Icon covered the ink too early'}
                $lastEdge=$edge
                $lastStep=$step
                if($icon.Opacity -gt 0){
                    $top=$icon.TranslatePoint([Windows.Point]::new(0,0),$intro).Y
                    $bottom=$icon.TranslatePoint([Windows.Point]::new(0,54),$intro).Y
                    if($copy.Opacity -gt 0 -and $bottom -gt $copy.TranslatePoint([Windows.Point]::new(0,0),$intro).Y){
                        throw "Icon overlapped welcome text at $t"
                    }
                    if($top -lt 0 -or $bottom -gt (Read-Control '_labStart').TranslatePoint([Windows.Point]::new(0,0),$intro).Y){
                        throw "Icon escaped viewport or overlapped actions at $t"
                    }
                }
            }
            $landing=$icon.TranslatePoint([Windows.Point]::new(0,0),$anchor)
            if($lastStep -gt .02 -or $copy.Opacity -ne 1 -or $edge -ne $anchor.Width -or
               [math]::Abs($landing.X)+[math]::Abs($landing.Y) -gt .01 -or $original -ne $icon.Source){throw 'Abrupt or incomplete icon landing'}
            "PASS smooth landing at $($size[0])x$($size[1]), last step $([math]::Round($lastStep,4)) DIP"
        }
        Test-InkTransition
        $tile=$introType.GetField('paper',$private).GetValue($intro)
        $wide=$false
        for($i=0;$i -le 65;$i++){
            $introType.GetMethod('Pose',$private).Invoke($intro,@([double](2.56+$i/60)))
            $b=$tile.Data.Bounds
            if($b.X -lt 0 -or $b.Y -lt 0 -or $b.Right -gt $tile.Width -or $b.Bottom -gt $tile.Height){throw "Clipped ripple $i"}
            if($b.Width -gt $icon.Width -or $b.Height -gt $icon.Height){$wide=$true}
        }
        if(!$wide -or [math]::Abs($b.Width-$icon.Width)+[math]::Abs($b.Height-$icon.Height) -gt .001){throw 'No wave or incorrect tile size'}
        "PASS liquid tile edge clearance and icon size"
        $sourceParams=[Windows.Interop.HwndSourceParameters]::new('MSF startup input test',1080,680)
        $sourceParams.WindowStyle=[int]::MinValue
        $src=[Windows.Interop.HwndSource]::new($sourceParams)
        $key=[Windows.Input.KeyEventArgs]::new([Windows.Input.Keyboard]::PrimaryDevice,$src,0,[Windows.Input.Key]::Escape)
        $key.RoutedEvent=[Windows.Input.Keyboard]::PreviewKeyDownEvent
        $win.RaiseEvent($key)
        if(!$key.Handled){throw 'Escape was ignored'}
        Test-LiquidSkip
        $win.HandleStartupArgs(@())
        $click=[Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice,0,[Windows.Input.MouseButton]::Left)
        $click.RoutedEvent=[Windows.Input.Mouse]::PreviewMouseDownEvent
        $win.RaiseEvent($click)
        if($click.Handled){throw 'First click consumed'}
        Test-LiquidSkip
        foreach($at in @(.8,1.72,2.57,3.22,3.89,4.92)){
            $win.HandleStartupArgs(@())
            $intro=Read-Control '_intro'
            $win.Content.UpdateLayout()
            $introType.GetMethod('Pose',$private).Invoke($intro,@($at))
            $win.RaiseEvent($click)
            Test-LiquidSkip
        }
        "PASS native poses, icon, button clearance, Escape and liquid skip during spin, ink and docking"
    }
    $win.HandleStartupArgs(@('--from-ps'))
    $win.GetType().GetField('_isBusyIo',$private).SetValue($win,$true)
    Invoke-WindowMethod UpdateInspectorState
    Invoke-WindowMethod ShowInputProgress @(40,'reading')
    if($canPlay){
        $intro=Read-Control '_intro'
        if(!$intro -or !$introType.GetField('FromPhotoshop',$private).GetValue($intro) -or (Read-Control '_loading').Opacity -ne 0){throw 'PS loader covered or dismissed intro'}
        $win.Content.UpdateLayout()
        foreach($t in @(0.5,2.0,3.33,4.5,4.75)){
            $introType.GetMethod('Pose',$private).Invoke($intro,@($t))
            if($intro.Opacity -le 0 -or ($t -le 4.5 -and $intro.Opacity -ne 1)){throw "PS intro dropped early at $t"}
        }
        $win.RaiseEvent($click)
        Test-LiquidSkip
        if(!(Read-Control '_isBusyIo') -or (Read-Control '_loading').Opacity -ne 1 -or !(Read-Control '_loading').IsHitTestVisible){throw 'Skipping cancelled or blocked Photoshop read'}
    }
    if((Read-Control '_loading').Visibility -ne 'Visible' -or (Read-Control '_cancelLoad').Visibility -ne 'Visible' -or
        (Read-Control '_largeProgress').Value -ne 8){throw 'Read progress or cancel hidden'}
    $win.GetType().GetField('_isBusyIo',$private).SetValue($win,$false)
    Invoke-WindowMethod UpdateInspectorState
    if((Read-Control '_loading').Visibility -ne 'Collapsed'){throw 'Progress remained active'}
    Assert-Idle
    "PASS progress takeover, read cancellation control and Photoshop startup routing"
} finally {
    if($src){$src.Dispose()}
    if($win){Invoke-WindowMethod StopIntro}
    $env:STARSOFT_DATA_ROOT=$oldData
    $env:STARSOFT_LOW_MEMORY=$oldLow
}

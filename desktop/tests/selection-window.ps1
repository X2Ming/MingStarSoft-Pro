# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Use an enabled, unrestricted ranked filter in both steps. No desktop input.
param([Parameter(Mandatory=$true)][string]$Scratch,[Parameter(Mandatory=$true)][string]$Project,[switch]$Screens,[switch]$Dense)
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Get-PanelValue([string]$name){
    return $panel.GetType().GetField($name,$flags).GetValue($panel)
}
function Assert-Selection([int]$expected,[string]$label){
    $stats=Get-PanelValue Last
    if($stats.actual -ne $expected -or ($stats.lit | Measure-Object -Sum).Sum -ne $expected){
        throw "$($label) expected $expected got $($stats.actual)"
    }
    $map=Read-StateField '_rangeMap'
    if($map.Visibility -ne 'Visible'){throw "$label has no live selection rings"}
    $data=$map.GetType().GetField('Data',$flags).GetValue($map)
    $length=$map.GetType().GetField('End',$flags).GetValue($map)
    $hits=0
    for($k=3;$k -lt $length;$k+=5){if($data[$k] -ge 0){$hits++}}
    if($hits -ne $expected){throw "$label marker count $hits vs $expected"}
}
try{
    "output $dir"
    $inst.Content.Measure([Windows.Size]::new(1450,922))
    $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
    Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
    Wait-Frame 85
    Invoke-TestMethod 'FitViewport';Update-UiQueue
    foreach($j in @(2,3)){
        if((Read-StateField '_params').step -ne $j){Invoke-TestMethod 'GoToStep' @([int]$j);Wait-Frame 60}
        $panel=(Read-StateField '_ranges')[$j]
        $view=Get-PanelValue View
        $view.SetSelectedIndex(0,$false)
        $position=Get-PanelValue Position
        $s=Get-PanelValue Last
        if(!$s -or $s.total -lt 10 -or $s.actual -ne $s.total){throw 'Fixture must start with all stars selected'}
        $total=$s.total
        $lookup=[IO.File]::ReadAllBytes((Read-StateField '_jobDir')+'\range-guide.bin')
        Invoke-TestMethod 'BeginAdjustment' @($position)
        if(!(Read-StateField '_localRange')){throw 'local selector missing'}
        $times=@()
        foreach($n in @(0,1600,3100,4750,7200,9000,10000,5200,8350)){
            $t=[Diagnostics.Stopwatch]::StartNew()
            $position.Value=$n/100.0
            $times+=$t.Elapsed.TotalMilliseconds
            $expected=[Math]::Max(0,[int][BitConverter]::ToSingle($lookup,$n*4))
            Assert-Selection $expected "step $j position $n"
            Update-UiQueue
            Assert-Selection $expected 'after draft'
        }
        $drawing=[Windows.Media.VisualTreeHelper]::GetDrawing((Read-StateField '_rangeMap'))
        if(!$drawing -or $drawing.Children.Count -lt [Math]::Min(12,$total-1)){throw 'no rendered ellipses'}
        "step=$j selected=$expected rings=$($drawing.Children.Count)"
        "step=$j synchronousMs=$([Math]::Round(($times|Sort-Object)[4],2)) actual=$expected"
        if($Screens){Save-StageScreen "selection-$j-range"}
        Invoke-TestMethod 'EndAdjustment' @($position)
        if((Read-StateField '_rangeMap').Visibility -ne 'Collapsed'){throw 'effect view not restored'}
        Wait-Frame 60
        if((Get-PanelValue Last).actual -ne $expected){throw 'end rank diverged on release'}
        foreach($mode in @(1,2)){
            $view.SetSelectedIndex($mode,$false);Invoke-TestMethod 'RefreshRangeOverlay'
            $fade=(Read-StateField '_knobs')[$(if($j -eq 2){'boostFade'}else{'softFade'})]
            Invoke-TestMethod 'BeginAdjustment' @($fade)
            $fade.Value=if($mode -eq 1){53}else{36}
            Assert-Selection $expected 'fade'
            Invoke-TestMethod 'EndAdjustment' @($fade)
            if($view.SelectedIndex -ne $mode -or (Read-StateField '_rangeMap').Visibility -ne 'Visible'){throw 'persistent view lost'}
            Wait-Frame 60
        }
    }

    if($Dense){
        $view.SetSelectedIndex(0,$false)
        $original=Invoke-TestMethod 'StepFilters'
        $before=$original.detail.amount
        Invoke-TestMethod 'AddGentleFilter'
        Wait-Frame 120
        $filters=Invoke-TestMethod 'StepFilters'
        $d=(Read-StateField '_params').detail
        if($filters.Count -ne 2 -or $filters[0].detail['amount'] -ne $before -or !$filters[1].selected -or $d['softGentle'] -ne 1 -or $d['model'] -ne 2){throw 'new layer changed the first filter'}
        $stats=Get-PanelValue Last
        "dense total=$($stats.total) actual=$($stats.actual) fullyCovered=$($stats.previous) partial=$($stats.partial)"
        if($stats.small -le 0 -or $stats.actual -ne ($stats.total-$stats.previous)){throw 'dense coverage incorrect'}
        if($Screens){(Read-StateField '_inspector').ScrollToTop();Save-StageScreen 'gentle-layer'}
        Invoke-TestMethod 'BeginAdjustment' @($position)
        if(!(Read-StateField '_localRange')){throw 'dense selector missing'}
        $times=@()
        foreach($v in @(80,44,64,100,94,98,97,95,96)){
            $t=[Diagnostics.Stopwatch]::StartNew()
            $position.Value=$v
            $times+=$t.Elapsed.TotalMilliseconds
            $denseHits=(Get-PanelValue Last).actual
            if($denseHits -gt $stats.total){throw 'more hits than stars'}
            Update-UiQueue
        }
        "dense callbackMs=$([Math]::Round(($times|Sort-Object)[4],2)) actual=$denseHits"
        Assert-Selection $denseHits 'dense'
        if($Screens){(Read-StateField '_inspector').ScrollToVerticalOffset(360);Save-StageScreen 'gentle-range'}
        Invoke-TestMethod 'EndAdjustment' @($position)
        Wait-Frame 120
        if((Get-PanelValue Last).actual -ne $denseHits){throw 'dense on release differs from local result'}

        # A normal layer after the supplement must remain independent, even
        # if the first two already cover the entire target interval.
        Invoke-TestMethod 'AddFilter' @($false)
        Wait-Frame 120
        $filters=Invoke-TestMethod 'StepFilters'
        $d=(Read-StateField '_params').detail
        if($filters.Count -ne 3 -or !$filters[2].selected -or !$filters[1].detail['softGentle'] -or
            $d['softGentle'] -or $d['softRest'] -or $d['softSmall'] -or $d['softFine']){throw 'regular layer inherited supplement settings'}
        $selected=Get-PanelValue Last
        if($selected.total -ne $total -or $selected.actual -ne $total){throw 'regular pool not restored'}
        Invoke-TestMethod 'BeginAdjustment' @($position)
        $position.Value=93.2
        $expected=[int][BitConverter]::ToSingle($lookup,9320*4)
        Assert-Selection $expected 'third layer during drag'
        "third drag expected=$expected actual=$($selected.actual) previous=$($selected.previous)"
        Invoke-TestMethod 'EndAdjustment' @($position)
        Wait-Frame 120
        $settled=Get-PanelValue Last
        "third settled rendering=$(Read-StateField '_isRendering') total=$($settled.total) auto=$($settled.automatic) actual=$($settled.actual) previous=$($settled.previous)"
        if($settled.actual -ne $expected -or $settled.previous -or $settled.limited -or $settled.total -ne $total){throw 'normal selection excluded after release'}
        if($Screens){(Read-StateField '_inspector').ScrollToVerticalOffset(285);Save-StageScreen 'third-result'}
    }
    'PASS range gestures before drafts, during drafts and after release'
}finally{Invoke-TestMethod 'ShutdownSession'}

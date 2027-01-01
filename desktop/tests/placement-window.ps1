# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming
# Exercise continuous placement without capturing or moving the desktop pointer.
param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='',[switch]$Screens)
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Get-MaskCount { $typ.GetProperty("ActiveMasks",$flags).GetValue($inst,$null).Count }
function Set-EditorField([string]$name,$value){$typ.GetField($name,$flags).SetValue($inst,$value)}
function Get-MaskPosition($mask,[double]$dx=0,[double]$dy=0){
    $info=Read-StateField '_source'
    $unit=[Math]::Min($info.Width,$info.Height)
    Invoke-TestMethod 'SourcePxToScreen' @([double]($mask.cx*$info.Width+$dx*$unit),[double]($mask.cy*$info.Height+$dy*$unit))
}
function Add-AtBlank([double]$x,[double]$y,[string]$kind){
    $a=Get-MaskPosition @{cx=$x;cy=$y}
    Invoke-TestMethod 'UpdateUPointHoverCursor' @($a)
    if((Read-StateField '_viewportHost').Cursor -ne [Windows.Input.Cursors]::Cross){throw 'blank area is not armed'}
    $n=Get-MaskCount
    if(!(Invoke-TestMethod 'TryBeginUPointGesture' @($a)) -or (Get-MaskCount) -ne ($n+1)){throw 'expected one placement'}
    if((Read-StateField '_upointAddKind') -ne $kind -or (Invoke-TestMethod 'ActiveUPoint').kind -ne $kind){throw 'placement lost'}
}
function Check-Control($m,$pos,[string]$action,[bool]$alt=$false){
    $a=@($pos,$alt,$null)
    $hit=Invoke-TestMethod 'UPointTargetAt' $a
    if($hit -ne $action -or $a[2].id -ne $m.id){throw "wrong handle $hit expected $action"}
    if($alt){return}
    Invoke-TestMethod 'UpdateUPointHoverCursor' @($pos)
    if((Read-StateField '_viewportHost').Cursor -eq [Windows.Input.Cursors]::Cross){throw 'handle showed placement cursor'}
}
function Edit-Control($m,[string]$action,[double]$x,[double]$y,[double]$toX,[double]$toY,[bool]$commit=$true){
    $kind=Read-StateField '_upointAddKind'
    $a=Get-MaskPosition $m $x $y
    $b=Get-MaskPosition $m $toX $toY
    Check-Control $m $a $action
    $n=Get-MaskCount
    if(!(Invoke-TestMethod 'TryBeginUPointGesture' @($a)) -or (Get-MaskCount) -ne $n -or (Invoke-TestMethod 'ActiveUPoint').id -ne $m.id){
        throw "handle $action added a mask or selected the wrong pin"
    }
    # The test window is off-screen. Only emulate successful CaptureMouse.
    if(!(Read-StateField '_draggingUPoint')){
        Set-EditorField '_draggingUPoint' $true
        Set-EditorField '_upointDragAction' $action
        Set-EditorField '_upointDragSnapshot' $m.Clone()
        Set-EditorField '_upointDragStartSrc' (Invoke-TestMethod 'ScreenToSourcePx' @($a))
        Set-EditorField '_upointDragMoved' $false
    }
    Invoke-TestMethod 'UpdateUPointDrag' @($b)
    if((Read-StateField '_upointReadout').Text -notmatch 'px'){throw 'no size readout'}
    if($Screens -and $action -eq 'east'){Save-StageScreen 'edit-while-placing'}
    Invoke-TestMethod 'FinishUPointDrag' @($commit)
    if((Get-MaskCount) -ne $n -or (Read-StateField '_upointAddKind') -ne $kind){throw 'continuous placement did not resume'}
}
try{
    "output $dir"
    $inst.Content.Measure([Windows.Size]::new(1450,922))
    $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
    Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
    Wait-Frame
    if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
    if((Read-StateField '_params').step -ne 3){Invoke-TestMethod 'GoToStep' @(3);Wait-Frame}
    Invoke-TestMethod 'FitViewport';Update-UiQueue
    $start=Get-MaskCount
    Invoke-TestMethod 'ToggleUPointAddMode' @('point')
    Add-AtBlank .29 .37 'point'
    $first=Invoke-TestMethod 'ActiveUPoint'
    Add-AtBlank .65 .63 'point'
    $second=Invoke-TestMethod 'ActiveUPoint'
    Edit-Control $first 'move' 0 0 0 0
    Edit-Control $first 'east' .16 0 .23 0
    if([Math]::Abs($first.rx-.23) -gt .000001 -or $first.ry -ne .16 -or $second.rx -ne .16){throw 'resize touched the wrong axis or pin'}
    Check-Control $first (Get-MaskPosition $first (-.23) 0) 'west'
    Check-Control $first (Get-MaskPosition $first 0 (-.16)) 'north'
    Check-Control $first (Get-MaskPosition $first 0 .16) 'south'
    Check-Control $first (Get-MaskPosition $first .138 .128) 'rotate' $true
    Edit-Control $first 'uniform' .138 .128 .1725 .16 $false
    if($first.ry -ne .16){throw 'cancel left a size change'}
    Edit-Control $first 'diffusion' 0 .08 0 .04
    if($first.df -ne 75){throw 'inner rim did not adjust diffusion'}
    Add-AtBlank .74 .3 'point'
    Invoke-TestMethod 'ToggleUPointAddMode' @('line')
    Add-AtBlank .56 .75 'line'
    $line=Invoke-TestMethod 'ActiveUPoint'
    Check-Control $line (Get-MaskPosition $line 0 (-.12)) 'angle'
    Edit-Control $line 'gap' .25 -.12 .25 -.17
    if([Math]::Abs($line.gap-.17) -gt .000001){throw 'gap did not change'}
    Edit-Control $first 'move' 0 0 .03 0
    Add-AtBlank .14 .84 'line'
    if((Get-MaskCount) -ne $start+5){throw 'extra placement'}
    if(!(Invoke-TestMethod 'CancelPlacement') -or (Read-StateField '_upointAddKind')){throw 'cannot exit'}
    Wait-Frame
    if((Get-MaskCount) -ne $start+5){throw 'result stale after render'}
    'PASS 5 blank clicks = 5 masks; selection, resize, cancel, feather, line gap, move, resume and exit'
}finally{Invoke-TestMethod 'ShutdownSession'}

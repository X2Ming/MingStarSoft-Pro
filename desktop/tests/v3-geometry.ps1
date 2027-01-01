# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Copyright (c) 2026 X2Ming

param([Parameter(Mandatory=$true)][string]$Scratch,[string]$Project='')
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Project $Project -Harness
function Assert-ValueNear([double]$value,[double]$expected,[string]$message){
 if([Math]::Abs($value-$expected) -gt .000001){throw "$message actual $value expected $expected"}
}
function Set-EditorField([string]$name,$value){$typ.GetField($name,$flags).SetValue($inst,$value)}
function Get-ScreenPosition($mask,[double]$dx,[double]$dy) {
 $info=Read-StateField '_source'
 $k=[math]::Min($info.Width,$info.Height)
 $x=$mask.cx*$info.Width+$dx*$k
 $y=$mask.cy*$info.Height+$dy*$k
 Invoke-TestMethod 'SourcePxToScreen' @([double]$x,[double]$y)
}
# Replay the production WPF hit test + drag math without moving the user's mouse.
function Test-UPointDrag($m,[string]$action,[double]$x0,[double]$y0,[double]$x1,[double]$y1,[bool]$commit=$true) {
 $a=Get-ScreenPosition $m $x0 $y0
 $b=Get-ScreenPosition $m $x1 $y1
 $hit=Invoke-TestMethod 'HitTestMask' @($a,$m,($action -eq 'rotate'))
 if($action -ne 'sample' -and $hit -ne $action){throw "geometry $action hit $hit"}
 Set-EditorField '_draggingUPoint' $true
 Set-EditorField '_upointDragAction' $action
 Set-EditorField '_upointDragSnapshot' $m.Clone()
 Set-EditorField '_upointDragStartSrc' (Invoke-TestMethod 'ScreenToSourcePx' @($a))
 Set-EditorField '_upointDragMoved' $false
 Invoke-TestMethod 'UpdateUPointDrag' @($b)
 Invoke-TestMethod 'FinishUPointDrag' @($commit)
 Wait-Frame
}
try{
 $inst.Content.Measure([Windows.Size]::new(1450,922))
 $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
 Invoke-TestMethod 'BeginOpenProject' @([string]$Project);Wait-Frame
 if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
 Invoke-TestMethod 'GoToStep' @(3);Wait-Frame
 Invoke-TestMethod 'FitViewport'
 $p1=$inst.AddUPointAt('point',.28,.66);Wait-Frame
 $l1=$inst.AddUPointAt('line',.62,.65);Wait-Frame
 $p=$inst.AddUPointAt('point',.48,.43);Wait-Frame
 $p=Invoke-TestMethod 'ActiveUPoint';$original=$p.Clone()
 Test-UPointDrag $p 'east' .16 0 .24 0
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.rx .24 'east'
 Assert-ValueNear $p.ry .16 'east cross-axis'
 Test-UPointDrag $p 'west' -.24 0 -.28 0
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.rx .28 'west'
 Test-UPointDrag $p 'north' 0 -.16 0 -.19
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.ry .19 'north'
 Test-UPointDrag $p 'south' 0 .19 0 .21
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.ry .21 'south'
 $u=[Math]::Sqrt(.5)
 Test-UPointDrag $p 'uniform' (.28*$u) (.21*$u) (.14*$u) (.105*$u)
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.rx .14 'uniform x'
 Assert-ValueNear $p.ry .105 'uniform y'
 Test-UPointDrag $p 'diffusion' .07 0 .098 0
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.df 30 'inner contour'
 Test-UPointDrag $p 'sample' 0 0 .16 .14
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.cx $original.cx 'Ctrl sample x'
 Assert-ValueNear $p.cy $original.cy 'Ctrl sample y'
 if($null -eq $p.sx -or [Math]::Abs($p.sx-$p.cx) -lt .001){throw 'sample not separated'}
 Test-UPointDrag $p 'rotate' (.14*$u) (.105*$u) (-.105*$u) (.14*$u)
 $p=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $p.angle ([Math]::PI/2) 'Alt rotate'
 $old=$p.Clone()
 Test-UPointDrag $p 'move' 0 0 .16 -.10 $false
 $p=Invoke-TestMethod 'ActiveUPoint'
 if(!$old.SameAs($p)){throw 'point cancel failed'}
 Save-StageScreen 'ellipse'
 $l=$inst.AddUPointAt('line',.71,.35);Wait-Frame
 Test-UPointDrag $l 'gap' .13 -.12 .13 -.21
 $l=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $l.gap .21 'line width'
 Test-UPointDrag $l 'angle' 0 -.21 .21 0
 $l=Invoke-TestMethod 'ActiveUPoint'
 Assert-ValueNear $l.angle ([Math]::PI/2) 'line normal'
 Assert-ValueNear $l.gap .21 'line rotate width'
 $siblings=(Read-StateField '_params').localMasks
 $p=$siblings[-2];$p1=$siblings[-4];$l1=$siblings[-3]
 if($l1.gap -ne .12 -or $p1.rx -ne .16){throw 'sibling changed'}
 Save-StageScreen 'line'
 $saved="$dir\mixed-shapes.starsoft"
 [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$saved,[Threading.CancellationToken]::None)
 Invoke-TestMethod 'BeginOpenProject' @($saved);Wait-Frame
 $m=(Read-StateField '_params').localMasks
 if(!$m[-1].SameAs($l) -or !$m[-2].SameAs($p)){throw 'geometry reopen'}
 'PASS WPF hit tests, four axes, uniform scaling, inner contour, rotate, detached sample, rollback, two independent points and lines, saved geometry'
}finally{Invoke-TestMethod 'ShutdownSession'}

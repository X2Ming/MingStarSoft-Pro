# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Off-screen checks. Use manual.cjs <scratch> first. Never open a real user's document or browser.
param([Parameter(Mandatory=$true)][string]$Scratch,[switch]$Screens)
. "$PSScriptRoot\v3-window.ps1" -Scratch $Scratch -Harness
function Assert-Lens {
    $p=Read-StateField '_params'
    $sections=Read-StateField '_sections'
    if($p.detail['model'] -ne 2 -or $sections['filterGrades'].Visibility -ne 'Visible' -or
       $sections['filter'].Visibility -ne 'Visible' -or $sections['psf'].Visibility -ne 'Collapsed' -or
       $sections['far'].Visibility -ne 'Collapsed' -or (Read-StateField '_legacyOptics').Visibility -ne 'Collapsed'){
        throw 'Lens is not the only active model'
    }
}
function Assert-Legacy([int]$model){
    $p=Read-StateField '_params'
    $legacy=Read-StateField '_legacyOptics'
    $section=@('far','psf')[$model]
    $sections=Read-StateField '_sections'
    if($p.detail['model'] -ne $model -or $legacy.Visibility -ne 'Visible' -or
       $sections[$section].Visibility -ne 'Visible' -or $sections['filterGrades'].Visibility -ne 'Collapsed' -or
       $sections['filter'].Visibility -ne 'Collapsed'){throw "lost legacy model $model"}
}
try {
    "output $dir"
    $inst.Content.Measure([Windows.Size]::new(1450,922))
    $inst.Content.Arrange([Windows.Rect]::new(0,0,1450,922))
    Invoke-TestMethod 'ShowPerformance'
    Update-UiQueue
    $body=(Read-StateField '_sheet').Children[0].Child
    $credit=$body.Children[$body.Children.Count-1].Children[1]
    $link=$credit.Inlines.LastInline
    if($credit.Text -notlike '*X_ming*' -or $link.NavigateUri.AbsoluteUri -cne 'https://github.com/X2Ming' -or
       $credit.ActualWidth -lt 195){throw 'Profile missing or obscured'}
    if($Screens){Save-StageScreen 'credit'}
    Invoke-TestMethod 'CloseSheet'
    Invoke-TestMethod 'BeginOpenProject' @([string]$Project)
    Wait-Frame
    Invoke-TestMethod 'FitViewport'
    if(!(Read-StateField '_params').manual){Invoke-TestMethod 'SwitchMode' @($true);Wait-Frame}
    Invoke-TestMethod 'GoToStep' @([int]3); Wait-Frame
    if((Read-StateField '_choices').ContainsKey('model') -or $typ.GetField('_upointModelSeg',$flags)){throw 'legacy selector still installed'}
    foreach($index in 0..3){
        Invoke-TestMethod 'SetGrade' @([int]$index,$false)
        Wait-Frame
        Assert-Lens
        $p=Read-StateField '_params'
        $g=(Read-StateField '_spec').grades[$index]
        if($p.detail['amount'] -ne $g[0] -or $p.detail['size'] -ne $g[1] -or $p.detail['swell'] -ne $g[2]){
            throw 'Optical grade values changed'
        }
    }
    if($Screens){Save-StageScreen 'lens'}
    'PASS profile link, single lens selector and grades 1-4'
    # Simulate saved legacy rows with independent local recipes. Copying is
    # intentionally different from adding a new lens on top of an old layer.
    foreach($model in 0..1){
        $p=Read-StateField '_params'
        $row=Invoke-TestMethod 'EnsureFilter'
        $row.legacy=$true
        $p.detail['model']=$model
        $p.detail['amount']=236+$model
        $old=$inst.AddUPointAt('point',.47,.48)
        $old.model=1-$model
        $old.amount=153
        Invoke-TestMethod 'RefreshControls'
        Invoke-TestMethod 'ParametersChanged'
        Wait-Frame
        Assert-Legacy $model
        $new=$inst.AddUPointAt('line',.68,.60)
        Wait-Frame
        if($new.model -ne 2 -or $old.model -ne (1-$model)){throw 'local model migration'}
        Invoke-TestMethod 'AddFilter' @($true);Wait-Frame
        Assert-Legacy $model
        $originalId=$row.id
        $copy=@(Invoke-TestMethod 'StepFilters' | Where-Object {$_.selected})[0]
        if($copy.id -eq $originalId -or !$copy.legacy -or $copy.masks[0].model -ne (1-$model) -or
           $copy.masks[0].amount -ne 153 -or $copy.detail['amount'] -ne (236+$model)){throw 'copy changed saved recipe'}
        $ext=if($model -eq 0){'msf'}else{'starsoft'}
        $saved="$dir\legacy-$model.$ext"
        $before=Get-PreviewDigest ((Read-StateField '_jobDir')+'\after.rgb')
        [StarSoftDesktop.ProjectIO]::Save((Read-StateField '_jobDir'),$saved,[Threading.CancellationToken]::None)
        Invoke-TestMethod 'BeginOpenProject' @([string]$saved);Wait-Frame
        Assert-Legacy $model
        $after=Get-PreviewDigest ((Read-StateField '_jobDir')+'\after.rgb')
        $p=Read-StateField '_params'
        if($before -ne $after -or $p.localMasks[0].model -ne (1-$model) -or $p.localMasks[0].amount -ne 153 -or
           $p.detail['amount'] -ne (236+$model)){throw 'legacy reopen changed pixels or settings'}
        Invoke-TestMethod 'AddGentleFilter';Wait-Frame
        Assert-Lens
        Invoke-TestMethod 'SelectFilter' @([string]$originalId);Wait-Frame
        Assert-Legacy $model
        Invoke-TestMethod 'AddFilter' @($false);Wait-Frame
        Assert-Lens
        "PASS legacy model $model, local recipe, copy, save, reopen, normal and fine lens"
    }
}finally{Invoke-TestMethod 'ShutdownSession'}

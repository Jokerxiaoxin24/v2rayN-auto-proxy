# 从根目录运行，仅使用离线样本。个人头像预览只保存在被忽略的 preview 文件夹
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Set-Location -LiteralPath $root
. "$root\bubble.ps1" -Preview -NoRun
. "$root\tests\render.ps1"
[void](New-Item -ItemType Directory -Path preview -Force)
function Export-BubbleViews([string]$prefix) {
    Update-Panel
    Export-View $window.Content ($prefix+'bubble') 122 122 2
    $b.Flyout.Measure([Windows.Size]::new(346,850))
    Export-View $b.Flyout ($prefix+'panel') 346 $b.Flyout.DesiredSize.Height
}
Update-Desktop
Export-View $main.Content main 988 656
Export-BubbleViews ''
Edit-Preferences Night
Update-Desktop
Export-View $main.Content night 988 656 1.5
$d.LookTab.IsChecked=$true
Export-View $main.Content look 988 656 1.5
$d.LogTab.IsChecked=$true
Export-View $main.Content log 988 656 1.5
# 文档使用不带私人头像的默认版本
Edit-Preferences Day
$b.Avatar.Fill=$null
$b.Placeholder.Visibility='Visible'
$b.Mini.Fill=$null
Export-BubbleViews 'public-'
$d.Portrait.Source=$null
$d.Monogram.Visibility='Visible'
$d.HomeTab.IsChecked=$true
Update-Desktop
Export-View $main.Content public-desktop 988 656

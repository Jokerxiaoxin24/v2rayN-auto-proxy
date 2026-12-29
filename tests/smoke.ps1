# Windows PowerShell 5.1, STA。只操作示例数据、离屏窗口和临时文件
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$root\bubble.ps1" -Preview -NoRun
function Assert-Ui($ok,$why) { if (!$ok) { throw "UI 测试失败 $why" } }
function Invoke-UiButton($button) {
    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
}
function Flush-Ui {
    [void]$window.Dispatcher.Invoke([action]{},[Windows.Threading.DispatcherPriority]::ApplicationIdle)
}
# 自定义图只参与本地显示，公开截图必须可以独立载入内置图
$bundledPath=Join-Path $root 'assets\sakuya.png'
$custom=@('avatar.png','avatar.jpg','avatar.jpeg') | ForEach-Object { Join-Path $root $_ } | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
$expected=if ($custom) { $custom } else { $bundledPath }
Assert-Ui ((Get-AvatarFile).FullName -eq $expected) '头像优先级'
Set-Portrait -DefaultOnly
Assert-Ui ($d.Portrait.Source.UriSource.LocalPath -eq $bundledPath -and $d.Monogram.Visibility -eq 'Collapsed') '内置插图'
Assert-Ui ($b.Avatar.Fill.ImageSource -eq $d.Portrait.Source -and $b.Mini.Fill.ImageSource -eq $main.Icon) '头像和图标一致'
Set-Portrait
Assert-Ui ($b.Placeholder.Visibility -eq 'Collapsed' -and $null -ne $d.Portrait.Source) '正常加载或回退到内置头像'
$main.WindowStartupLocation='Manual'; $main.Top=-10000; $main.Left=-10000
$window.Top=-10000; $window.Left=-10000; $window.ShowActivated=$false; $main.ShowActivated=$false
$main.ShowInTaskbar=$false
$window.Show()
$main.Show()
Update-Views
Update-Panel
Flush-Ui
Assert-Ui ($main.IsVisible -and $window.IsVisible -and $d.Sheet.ActualWidth -gt 900) '窗口布局'
Assert-Ui ($d.DownSpeed.Text -and $d.DownLine.Data.Figures.Count -eq 1 -and $d.UpLine.Data.Figures.Count -eq 1) '双曲线'
Assert-Ui ($b.Label.Text -eq '328' -and $d.State.Text -eq '代理正常') '实时显示'
Invoke-UiButton $d.Privacy
Update-Panel
Assert-Ui ($look.Private -and !$d.CopyIP.IsEnabled -and $d.PrivacySlash.Visibility -eq 'Visible') '隐私切换'
foreach ($field in $d.IP.Text,$d.IP.ToolTip,$d.Location.Text,$d.Location.ToolTip,$b.IP.Text,$b.Place.Text,$b.Check.Text,$d.Check.Text) {
    Assert-Ui ($field -notmatch '203\.0|东京|日本|JP') '提示和面板不应包含出口'
}
Invoke-UiButton $d.Privacy
Update-Panel
Assert-Ui ($d.CopyIP.IsEnabled -and $d.IP.Text -eq $ipLine -and $b.Place.Text -eq $locLine) '恢复显示'
Invoke-UiButton $d.Freeze
$geometry=$d.DownLine.Data
$stamp=$plotSamples[-1].At
Update-Session
Assert-Ui ($plotSamples[-1].At -eq $stamp -and $samples.ToArray()[-1].At -gt $stamp) '时停继续采样'
Assert-Ui ([object]::ReferenceEquals($geometry,$d.DownLine.Data)) '时停不重复绘图'
Invoke-UiButton $d.Five
Assert-Ui ($plotSamples.Count -eq 300) '五分钟历史'
Show-Reading 375
Assert-Ui ($d.Sample.Visibility -eq 'Visible' -and $d.Reading.Text.Contains('↑')) '读数'
Invoke-UiButton $d.Freeze
Invoke-UiButton $d.Minute
Assert-Ui ($null -eq $frozen -and $spanSeconds -eq 60) '恢复实时'
foreach ($test in @(@(499,'代理正常'),@(500,'延迟偏高'),@(1500,'延迟很高'))) {
    $lastMs=$test[0]; Update-Views; Assert-Ui ($d.State.Text -eq $test[1]) '延迟边界'
}
$failStreak=1; $lastMs=$null; Update-Views
Assert-Ui ($b.Label.Text -eq '?' -and !$breathing) '单次超时'
$netState='down'; $ksOn=$false; Update-Views; Record-Changes
Assert-Ui ($b.Label.Text -eq '×' -and $breathing -and $ring.StrokeDashArray.Count -gt 0) '掉线与保护关闭'
$leakCN=$true; Update-Views; Update-Panel
Assert-Ui ($b.Label.Text -eq 'CN' -and $b.Status.Text -eq $d.State.Text) '直连警告优先'
$samples.Clear()
foreach ($appMode in 'direct','direct-proxy') {
    Update-Views; Update-Panel; Record-Changes
    Assert-Ui ($b.Label.Text -eq '直连' -and !$breathing -and !$d.DownArea.Data -and !$b.DownLine.Data -and !$d.CopyIP.IsEnabled) '直连清空代理读数'
}
$appMode='proxy'; $leakCN=$false; $netState='unknown'; $failStreak=0; $ksOn=$null
Update-Views; Update-Panel
Assert-Ui ($d.State.Text -eq '检测中' -and !$d.Freeze.IsEnabled) '零样本'
Add-Sample (Get-Date) 0 0
Update-Views
Assert-Ui ($d.DownSpeed.Text -eq '0') '单样本'
$d.LookTab.IsChecked=$true
Invoke-UiButton $d.Night
$d.Size.Value=110; $d.Opacity.Value=60
Assert-Ui ($look.Theme -eq 'Night' -and $window.Width -gt 150 -and $window.Opacity -eq .6) '外观和滑块'
$preferenceFile=Join-Path ([IO.Path]::GetTempPath()) ("sakuya-test-"+[guid]::NewGuid()+".json")
try {
    $Preview=$false
    $look.Anchor=@{Device='test';X=.3;Y=.8}
    $look.Private=$true
    Save-Preferences
    $look.Size=72
    Save-Preferences
    $saved=[IO.File]::ReadAllText($preferenceFile) | ConvertFrom-Json
    Assert-Ui ($saved.Private -and $saved.Anchor.Device -eq 'test' -and $saved.Anchor.X -eq .3) '位置和隐私记忆'
    Assert-Ui ($saved.Size -eq 72 -and $saved.Theme -eq 'Night') '连续保存外观'
} finally {
    $Preview=$true
    [IO.File]::Delete($preferenceFile)
    [IO.File]::Delete("$preferenceFile.tmp")
}
Invoke-UiButton $d.Reset
Assert-Ui ($look.Private -and $null -eq $look.Anchor) '重置外观不会公开地址'
Assert-Ui ($look.Size -eq 86 -and $look.Theme -eq 'Day') '重置外观'
$d.LogTab.IsChecked=$true
Assert-Ui ($eventLog.Count -and $d.Events.Children.Count -eq $eventLog.Count) '事件记录'
Invoke-UiButton $d.ClearLog
Assert-Ui ($eventLog.Count -eq 0) '清空'
$d.HomeTab.IsChecked=$true
Flush-Ui
Assert-Ui ($d.Home.Visibility -eq 'Visible') '切回概览'
$main.Hide()
$script:exiting=$true
$main.Close()
$window.Close()
Write-Output 'PASS: desktop, bubble, panel, freeze, 60/300s, readings, states, themes, privacy, preferences, events'

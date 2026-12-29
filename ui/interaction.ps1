$area=[Windows.SystemParameters]::WorkArea
$factor=[math]::Min(1.0,[math]::Min($area.Width/988,$area.Height/656))
$main.Width=988*$factor; $main.Height=656*$factor
function Show-Desktop {
    $panel.IsOpen=$false
    if (!$main.IsVisible) { $main.Show() }
    $main.WindowState='Normal'
    [void]$main.Activate()
    Update-Desktop
}
function Show-Section {
    foreach ($page in 'Home','Look','Log') {
        $d[$page].Visibility=if ($d[$page+'Tab'].IsChecked) { 'Visible' } else { 'Collapsed' }
    }
    if ($d.LogTab.IsChecked) { Show-Events }
    Update-Desktop
}
# 鼠标短暂经过时不弹出面板，拖动、单击和右键都会取消等待
$hoverTimer=[Windows.Threading.DispatcherTimer]::new()
$hoverTimer.Interval=[TimeSpan]::FromMilliseconds(300)
$hoverTimer.Add_Tick({
    $hoverTimer.Stop()
    if ($window.IsMouseOver -and $look.Hover -and !$menu.IsOpen -and !$script:dragging -and
        [Windows.Input.Mouse]::LeftButton -eq 'Released' -and [Windows.Input.Mouse]::RightButton -eq 'Released') {
        Update-Panel
        $panel.IsOpen=$true
    }
})
$window.Add_MouseLeftButtonDown({
    $hoverTimer.Stop(); $panel.IsOpen=$false
    if ($_.LeftButton -ne 'Pressed') { return }
    $x=$window.Left; $y=$window.Top
    $script:dragging=$true
    try { $window.DragMove() } finally { $script:dragging=$false }
    if (([math]::Abs($window.Left-$x)+[math]::Abs($window.Top-$y)) -lt 3) {
        $window.Left=$x; $window.Top=$y
        Show-Desktop
    } else { Save-BubblePosition }
})
$window.Add_MouseEnter({
    if ($look.Motion) { Start-Scale 1.06 }
    if ($look.Hover -and !$menu.IsOpen -and !$script:dragging) { $hoverTimer.Start() }
})
$window.Add_MouseLeave({ $hoverTimer.Stop(); Start-Scale 1; $panel.IsOpen=$false })
$window.Add_Closed({
    $script:exiting=$true
    $panel.IsOpen=$false
    $main.Close()
    [Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown('Background')
})
$main.Add_Closing({
    if (!$script:exiting) {
        $_.Cancel=$true
        $main.Hide()
        if ($Preview) { $window.Dispatcher.BeginInvoke([Action]{ $window.Close() }) | Out-Null }
    }
})
$main.Add_KeyDown({ if ($_.Key -eq 'Escape') { $main.Close() } })
foreach ($handle in $d.CoverDrag,$d.TitleBar) {
    $handle.Add_MouseLeftButtonDown({ if ($_.LeftButton -eq 'Pressed') { $main.DragMove() } })
}
$d.Minimize.Add_Click({ $main.WindowState='Minimized' })
$d.HideMain.Add_Click({ $main.Close() })
foreach ($tab in $d.HomeTab,$d.LookTab,$d.LogTab) { $tab.Add_Checked({ Show-Section }) }
$d.ClearLog.Add_Click({ $eventLog.Clear(); Show-Events })
$d.Freeze.Add_Click({ Switch-Freeze })
$d.Minute.Add_Click({ Set-Range 60 })
$d.Five.Add_Click({ Set-Range 300 })
$d.ChartBox.Add_MouseMove({ Show-Reading ($_.GetPosition($d.Plot).X) })
$d.ChartBox.Add_MouseLeave({ Hide-Reading })
$d.Mode.Add_Click({ Switch-Connection })
$d.Shield.Add_Click({ Switch-Protection })
$copyTimer=[Windows.Threading.DispatcherTimer]::new()
$copyTimer.Interval=[TimeSpan]::FromSeconds(2)
$copyTimer.Add_Tick({ $d.CopyIP.Content=[string][char]0xE8C8; $d.CopyIP.ToolTip='复制出口 IP'; $copyTimer.Stop() })
$d.Privacy.Add_Click({ Edit-Preferences 'Privacy' })
$d.CopyIP.Add_Click({
    if ($look.Private -or !$d.CopyIP.IsEnabled) { return }
    try {
        [Windows.Clipboard]::SetText($d.IP.Text)
        $d.CopyIP.Content=[string][char]0xE73E; $d.CopyIP.ToolTip='已复制'
    } catch { $d.CopyIP.ToolTip='剪贴板忙，请重试' }
    $copyTimer.Start()
})
foreach ($key in 'Day','Night','Reset','Hover','Motion') { $d[$key].Add_Click({ Edit-Preferences $this.Name }) }
foreach ($key in 'Size','Opacity') { $d[$key].Add_ValueChanged({ Edit-Preferences $this.Name }) }

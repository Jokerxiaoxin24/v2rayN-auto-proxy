# 同一份显示状态给气泡、悬停面板和主窗口，避免三处判断不一致
function Get-DisplayState {
    $direct=$appMode -like 'direct*'
    $s=@{
        Title='检测中'; Tone='Muted'; Color='#9BAACB'; Label='···'; Icon=0xE895
        Direct=$direct; Breathing=$false; Detail=''; IP=$ipLine; Location=$locLine
        Protection='读取中'; Shield='Muted'; Check=$leakLine; CheckLabel='直连检测'
        Cold='—'; Warm='—'; Duration=(Format-Duration ((Get-Date) - $stateSince))
    }
    if ($direct) {
        $s.Title='直连模式'; $s.Tone='Accent'; $s.Color='#6BADFD'; $s.Label='直连'; $s.Icon=0xE7FC
        $s.IP='本机网络'; $s.Protection='暂停'; $s.Duration=Format-Duration ((Get-Date) - $modeChangedAt)
        $s.CheckLabel='应用名单'
        if ($appMode -eq 'direct-proxy') {
            $s.Location='名单程序走代理'; $s.Check="$($sensitiveNames.Count) 个应用仅允许使用代理"
        } else {
            $s.Location='直连'; $s.Check="$($sensitiveNames.Count) 个应用已封锁"
            if ($sensitiveSeen.Count) { $s.Check="已阻止 $($sensitiveSeen -join '、')" }
        }
        return $s
    }
    if ($look.Private) {
        $s.IP='•••.•••.•••.•••'
        $s.Location=if ($ipLine -eq '--') { $locLine } else { '出口已隐藏' }
        $s.Check=$s.Check -replace '^[A-Z]{2} · ', ''
    }
    if ($ksOn) { $s.Protection='已开启'; $s.Shield='Good' }
    elseif ($ksOn -eq $false) { $s.Protection='已关闭'; $s.Shield='Warn' }
    if ($null -ne $lastMs) { $s.Cold="$lastMs ms" }
    elseif ($failStreak) { $s.Cold='未测得' }
    if ($null -ne $warmMs) { $s.Warm="$warmMs ms" }
    if ($leakCN -or $netState -eq 'down') {
        $s.Tone='Bad'; $s.Color='#FF5A79'; $s.Breathing=$true; $s.Icon=0xE7BA
        if ($leakCN) { $s.Title='检测到直连'; $s.Label='CN' }
        else {
            $s.Title='代理掉线'; $s.Label='×'
            if ($missingText) { $s.Detail="$missingText 未运行" }
            elseif ($tunGoneSecs) { $s.Detail='TUN 网卡不可用' }
            else { $s.Detail='连续探测失败' }
        }
    } elseif ($failStreak -gt 0) {
        $s.Title='连接不稳'; $s.Tone='Warn'; $s.Color='#FFC25C'; $s.Label='?'; $s.Icon=0xE7BA
    } elseif ($netState -eq 'ok') {
        $s.Title='代理正常'; $s.Tone='Good'; $s.Color='#53DCAC'; $s.Icon=0xE839
        if ($null -ne $lastMs) {
            $s.Label="$lastMs"
            if ($lastMs -ge 1500) { $s.Color='#FF5A79'; $s.Title='延迟很高'; $s.Tone='Bad' }
            elseif ($lastMs -ge 500) { $s.Color='#FFC25C'; $s.Title='延迟偏高'; $s.Tone='Warn' }
        }
    }
    return $s
}
function Set-Value($view,$number,$unit,$text) {
    $parts=$text -split ' ',2
    $view[$number].Text=$parts[0]; $view[$unit].Text=$parts[1]
}
function Update-Ring {
    $s=$script:display
    $b.Label.Text=$s.Label
    $ring.Stroke=$s.Color; $b.Pill.BorderBrush=$ring.Stroke; $glow.Color=$ring.Stroke.Color
    if (!$s.Direct -and $script:ksOn -eq $false) { $ring.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('2.5 1.5') }
    else { $ring.StrokeDashArray=$null }
    $alarm=$s.Breathing -and $look.Motion
    if ($alarm -and !$script:breathing) { Start-Breathing; $script:breathing=$true }
    elseif (!$alarm -and $script:breathing) { Stop-Breathing; $script:breathing=$false }
}
function Update-Panel {
    $s=$script:display
    $b.Status.Text=$s.Title; $b.StatusDot.Fill=$main.Resources[$s.Tone]
    $b.Place.Text=$s.Location
    $b.Latency.Text="$($s.Cold)   /   $($s.Warm)"
    $b.IP.Text=$s.IP
    $b.Protection.Text=$s.Protection; $b.Protection.Foreground=$main.Resources[$s.Shield]
    $b.Check.Text=$s.Check; $b.CheckLabel.Text=$s.CheckLabel
    $b.Totals.Text="↓ $(Format-Bytes $sessionDown)    ↑ $(Format-Bytes $sessionUp)"
    $b.Since.Text=if ($s.Detail) { "$($s.Detail) · $($s.Duration)" } else { $s.Duration }
    $b.Version.Text=if ($updateVersion) { "新版 $updateVersion" } else { "v$AppVersion" }
    $b.Version.Foreground=if ($updateVersion) { $main.Resources['Warn'] } else { $main.Resources['Muted'] }
    $missing=$script:rateStatus -ne 'live'
    $b.Down.Text=if ($s.Direct -or $missing) { '—' } else { Format-Speed $downRate }
    $b.Up.Text=if ($s.Direct -or $missing) { '—' } else { Format-Speed $upRate }
    $points=$samples.ToArray()
    $recent=@($points | Where-Object { ($points[-1].At-$_.At).TotalSeconds -lt 60 })
    $peak=Set-Curve $b $recent 60 256 50
    $b.Spark.Visibility=if ($s.Direct) { 'Collapsed' } else { 'Visible' }
    $b.Caption.Text=if ($s.Direct) { '直连模式下暂停网速统计' } elseif ($missing) { Get-RateCaption } else { "最近 60 秒   ·   峰值 $(Format-Speed $peak)" }
}
function Update-Desktop {
    $s=$script:display
    $now=Get-Date
    $d.LocalTime.Text=$now.ToString('HH:mm')
    $d.LocalDate.Text=$now.ToString('M 月 d 日   ddd',[Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
    $d.SecondHand.Angle=$now.Second*6
    $d.Version.Text="Sakuya   ·   v$AppVersion"
    if (!$d.HomeTab.IsChecked) { return }
    $d.State.Text=$s.Title
    $d.StateBg.Fill=$main.Resources[$s.Tone]; $d.StateIcon.Foreground=$main.Resources[$s.Tone]; $d.StateIcon.Text=[char]$s.Icon
    $d.Duration.Text=if ($s.Detail) { "$($s.Detail) · $($s.Duration)" } elseif ($s.Direct) { "已直连 $($s.Duration)" } elseif ($netState -eq 'ok') { "已连接 $($s.Duration)" } else { "已持续 $($s.Duration)" }
    $d.Duration.ToolTip=$d.Duration.Text
    $d.IP.Text=$s.IP; $d.IP.ToolTip=$s.IP; $d.Location.Text=$s.Location; $d.Location.ToolTip=$s.Location
    $d.PrivacySlash.Visibility=if ($look.Private) { 'Visible' } else { 'Collapsed' }
    $d.Privacy.ToolTip=if ($look.Private) { '显示出口 IP 和位置' } else { '隐藏出口 IP 和位置' }
    $d.Privacy.Foreground=if ($look.Private) { $main.Resources['Accent'] } else { $main.Resources['Muted'] }
    $d.CopyIP.IsEnabled=!$look.Private -and !$s.Direct -and $s.IP -ne '--'
    $d.Shield.Foreground=$main.Resources[$s.Shield]
    $d.Shield.IsEnabled=!$Preview -and !$s.Direct -and $null -ne $ksOn
    $d.Protection.Text="断网保护 · $($s.Protection)"
    $d.Check.Text="$($s.CheckLabel)   $($s.Check)"; $d.Check.ToolTip=$d.Check.Text
    $d.ModeName.Text=if ($s.Direct) { '切回代理模式' } else { '切换到直连' }
    Set-Value $d Cold ColdUnit $s.Cold
    Set-Value $d Warm WarmUnit $s.Warm
    Set-Value $d Total TotalUnit (Format-Bytes ($sessionDown+$sessionUp))
    $d.Total.ToolTip="↓ $(Format-Bytes $sessionDown)    ↑ $(Format-Bytes $sessionUp)"
    Update-Chart
}
function Update-Views {
    $script:display=Get-DisplayState
    Update-Ring
    if ($panel.IsOpen) { Update-Panel }
    if ($main.IsVisible -and $main.WindowState -ne 'Minimized') { Update-Desktop }
}

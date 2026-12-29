# 只记状态转折和时间，不保存地址、流量或访问历史
$eventLog=[Collections.Generic.List[object]]::new()
$lastEventState=@{}
function Write-EventLine($title,$tone='Accent',$at=(Get-Date)) {
    $eventLog.Insert(0,@{Title=$title;Tone=$tone;At=$at})
    if ($eventLog.Count -gt 100) { $eventLog.RemoveAt(100) }
    if ($d.LogTab.IsChecked) { Show-Events }
}
function Show-Events {
    $d.Events.Children.Clear()
    if (!$eventLog.Count) {
        $empty=[Windows.Controls.TextBlock]::new()
        $empty.Text='暂无新事件'; $empty.Margin='0,20,0,0'; $empty.Foreground=$main.Resources['Muted']
        [void]$d.Events.Children.Add($empty)
        return
    }
    foreach ($item in $eventLog) {
        $row=[Windows.Controls.DockPanel]::new()
        $node=[Windows.Shapes.Ellipse]::new()
        $node.Width=9; $node.Height=9; $node.Margin='5,0,16,0'; $node.Fill=$main.Resources[$item.Tone]
        $time=[Windows.Controls.TextBlock]::new()
        $time.Text=$item.At.ToString('HH:mm:ss'); $time.FontFamily='Consolas'; $time.Width=92
        $time.Foreground=$main.Resources['Muted']
        $line=[Windows.Controls.TextBlock]::new()
        $line.Text=$item.Title; $line.TextWrapping='Wrap'; $line.Margin='0,14'
        [void]$row.Children.Add($node); [void]$row.Children.Add($time); [void]$row.Children.Add($line)
        $rule=[Windows.Controls.Border]::new()
        $rule.BorderBrush=$main.Resources['Line']; $rule.BorderThickness='0,0,0,1'; $rule.Child=$row
        [void]$d.Events.Children.Add($rule)
    }
}
function Record-Changes {
    $s=$script:display
    if ($lastEventState.Mode -ne $appMode) {
        Write-EventLine (@{'proxy'='代理模式';'direct'='直连模式';'direct-proxy'='直连模式 · 名单程序走代理'}[$appMode])
        $lastEventState.Clear(); $lastEventState.Mode=$appMode
    }
    if ($s.Direct) { return }
    if ($lastEventState.Net -ne $netState) {
        $title=if ($netState -eq 'ok') { '代理已连接' } elseif ($s.Detail) { "$($s.Title) · $($s.Detail)" } else { $s.Title }
        Write-EventLine $title $s.Tone
        $lastEventState.Net=$netState
    }
    if ($lastEventState.Ks -ne $ksOn -and $null -ne $ksOn) {
        Write-EventLine "断网保护$($s.Protection)" $s.Shield
        $lastEventState.Ks=$ksOn
    }
    if ($leakCN -and !$lastEventState.Alert) { Write-EventLine '检测到中国 IP 直连' Bad }
    $lastEventState.Alert=$leakCN
    if ($updateVersion -and $lastEventState.Update -ne $updateVersion) { Write-EventLine "发现新版本 $updateVersion" }
    $lastEventState.Update=$updateVersion
}

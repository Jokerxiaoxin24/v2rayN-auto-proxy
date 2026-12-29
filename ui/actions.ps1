# 右键菜单：断网保护开关 + 退出
$menu = New-Object System.Windows.Controls.ContextMenu
$openItem=[Windows.Controls.MenuItem]::new()
$openItem.Header='打开主窗口'
$openItem.Icon=[string][char]0xE80F
$openItem.Add_Click({ Show-Desktop })
[void]$menu.Items.Add($openItem)
$inspectItem=[Windows.Controls.MenuItem]::new()
$inspectItem.Header='在 ip.sb 查看出口'
$inspectItem.Icon=[string][char]0xE774
$inspectItem.Add_Click({ Start-Process 'https://ip.sb' })
$inspectItem.IsEnabled=!$Preview
[void]$menu.Items.Add($inspectItem)
[void]$menu.Items.Add([Windows.Controls.Separator]::new())
$ksItem = New-Object System.Windows.Controls.MenuItem
$ksItem.Icon=[string][char]0xEA18
function Switch-Protection {
    if ($Preview -or $script:appMode -like 'direct*' -or $null -eq $script:ksOn) { return }
    if ($script:ksOn) {
        $msg = "关闭后，代理一旦掉线，程序就会用你的中国 IP 直连出去。`n`n" +
               "一般只在登录校园网认证页这类时候临时关一下，用完记得打开（下次开机也会自动打开）。`n`n" +
               "确定要临时关闭吗？"
        $ans = [System.Windows.MessageBox]::Show($msg, '临时关闭断网保护', 'YesNo', 'Warning')
        if ($ans -ne 'Yes') { return }
        $task = 'killswitch-off'
    } else {
        $task = 'killswitch-on'
    }
    try {
        Start-ScheduledTask -TaskPath $TaskFolder -TaskName $task -ErrorAction Stop   # 计划任务以管理员身份去改防火墙
        $script:ksCountdown = 2                                                      # 2 秒后重新读状态
    } catch {
        [System.Windows.MessageBox]::Show("没找到计划任务 $TaskFolder$task，是不是还没运行 install.ps1？`n`n$($_.Exception.Message)", '断网保护', 'OK', 'Error') | Out-Null
    }
}
$ksItem.Add_Click({ Switch-Protection })
[void]$menu.Items.Add($ksItem)

# 模式切换：代理 ⇄ 直连（打游戏）
$modeItem = New-Object System.Windows.Controls.MenuItem
$modeItem.Icon=[string][char]0xE8AB
function Switch-Connection {
    if ($Preview) { return }
    if ($script:appMode -like 'direct*') {
        Start-ScheduledTask -TaskPath $TaskFolder -TaskName 'mode-proxy' -ErrorAction SilentlyContinue
        return
    }
    # ① 最严格那档（默认）：名单里的程序必须先全部关掉；"名单程序走代理"那档不用关
    $running = @()
    if (-not $DirectProxyApps) { $running = Get-RunningSensitive }
    if ($running.Count -gt 0) {
        $list = ($running | Group-Object ProcessName | ForEach-Object { "  • $($_.Name)（$($_.Count) 个进程）" }) -join "`n"
        $msg = "切到直连之前，这些程序要先关掉：`n`n$list`n`n" +
               "点「是」：我帮你关（先正常关闭，关不掉的强制结束。Claude 被关掉的话，跟 Claude 的对话也会断开）`n" +
               "点「否」：你自己去关，关完再来切"
        $ans = [System.Windows.MessageBox]::Show($msg, '切到直连模式', 'YesNo', 'Question')
        if ($ans -ne 'Yes') { return }
        foreach ($p in $running) { if ($p.MainWindowHandle -ne 0) { [void]$p.CloseMainWindow() } }   # 先礼貌地关窗口
        Start-Sleep -Seconds 3
        Get-RunningSensitive | Stop-Process -Force -ErrorAction SilentlyContinue                    # 还在的（后台进程）强制结束
        Start-Sleep -Milliseconds 800
        $left = Get-RunningSensitive
        if ($left.Count -gt 0) {
            [System.Windows.MessageBox]::Show("还有关不掉的：$(($left | ForEach-Object ProcessName | Select-Object -Unique) -join '、')。`n先手动关掉再切。", '切到直连模式', 'OK', 'Warning') | Out-Null
            return
        }
    }
    # ② 再确认一次
    if ($DirectProxyApps) {
        $msg = "切到直连后：`n`n" +
               "  • v2rayN 关掉 TUN 后重启，游戏走你自己的网络（延迟更低）`n" +
               "  • 名单里的程序（浏览器等）不用关，照常走代理；代理断了它们就断网，不会漏出中国 IP`n" +
               "  • 名单里不走系统代理、也没设代理环境变量的程序，直连期间会连不上网`n" +
               "  • 断网保护暂停`n`n" +
               "打完游戏记得右键气泡切回代理（重启电脑也会自动切回）。确定切换吗？"
    } else {
        $msg = "切到直连后：`n`n" +
               "  • v2rayN 会退出，所有流量走你自己的网络（游戏延迟更低）`n" +
               "  • 名单里的程序会被防火墙封锁，就算打开了也连不了网`n" +
               "  • 断网保护暂停`n`n" +
               "打完游戏记得右键气泡切回代理（重启电脑也会自动切回）。确定切换吗？`n`n" +
               "（想在直连时也能用浏览器：把 config.ps1 里的 `$DirectProxyApps 改成 `$true）"
    }
    $ans = [System.Windows.MessageBox]::Show($msg, '切到直连模式', 'YesNo', 'Warning')
    if ($ans -ne 'Yes') { return }
    try { Start-ScheduledTask -TaskPath $TaskFolder -TaskName 'mode-direct' -ErrorAction Stop }
    catch { [System.Windows.MessageBox]::Show("没找到计划任务 $($TaskFolder)mode-direct，是不是还没运行 install.ps1？`n`n$($_.Exception.Message)", '切到直连模式', 'OK', 'Error') | Out-Null }
}
$modeItem.Add_Click({ Switch-Connection })
$modeItem.IsEnabled=!$Preview
[void]$menu.Items.Add($modeItem)

# 有新版本时才出现：打开 GitHub 的发布页，让你自己看改了什么、决定要不要更新
$updateItem = New-Object System.Windows.Controls.MenuItem
$updateItem.Icon=[string][char]0xE896
$updateItem.Visibility = 'Collapsed'
$updateItem.Add_Click({ Start-Process "https://github.com/$RepoSlug/releases/latest" })
[void]$menu.Items.Add($updateItem)
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
$exitItem = New-Object System.Windows.Controls.MenuItem
$exitItem.Icon=[string][char]0xE7E8
$exitItem.Header = '退出气泡'
$exitItem.Add_Click({ $window.Close() })
[void]$menu.Items.Add($exitItem)
$window.ContextMenu = $menu
$window.Add_ContextMenuOpening({
    $hoverTimer.Stop()
    $panel.IsOpen = $false
    $inspectItem.IsEnabled=!$Preview -and !$look.Private
    $ksItem.IsEnabled=!$Preview -and $null -ne $script:ksOn
    $ksItem.Header=if ($null -eq $script:ksOn) { '正在读取断网保护' } elseif ($script:ksOn) { '临时关闭断网保护' } else { '开启断网保护' }
    if ($script:appMode -like 'direct*') {
        $modeItem.Header     = '切回代理模式'
        $ksItem.Visibility   = 'Collapsed'          # 直连模式下保护本来就是暂停的，不显示这个开关
    } else {
        $modeItem.Header     = '切换到直连模式'
        $ksItem.Visibility   = 'Visible'
    }
    if ($script:updateVersion) {
        $updateItem.Header     = "查看新版本 $($script:updateVersion)（你现在是 v$AppVersion）"
        $updateItem.Visibility = 'Visible'
    } else {
        $updateItem.Visibility = 'Collapsed'
    }
})

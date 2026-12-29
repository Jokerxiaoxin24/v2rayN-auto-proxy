# 原有的探测、模式与通知逻辑，没有 WPF 控件依赖

# ---- 断网保护：读状态 + 开关 ----
# 防火墙三个配置文件都"开启 + 出站默认拦截"才算开着（直接读注册表，不需要管理员，很快）
function Get-KillSwitchOn {
    foreach ($p in 'DomainProfile', 'StandardProfile', 'PublicProfile') {
        $key = "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\$p"
        if ([Microsoft.Win32.Registry]::GetValue($key, 'EnableFirewall', 0) -ne 1)        { return $false }
        if ([Microsoft.Win32.Registry]::GetValue($key, 'DefaultOutboundAction', 0) -ne 1) { return $false }
    }
    return $true
}
$ksOn        = $null       # $null = 还没读过
$ksCountdown = 0           # 每 5 秒读一次

# xray 的流量计数器
$statsUrl = "http://127.0.0.1:$StatsPort/debug/vars"

$lastUp = -1                # -1 表示"还没读过"
$lastDown = -1
$speedClock = [System.Diagnostics.Stopwatch]::StartNew()
$downRate = 0               # 当前下载速度（字节/秒）
$upRate   = 0
$sessionDown = 0            # 气泡开着以来，走代理一共下载了多少
$sessionUp   = 0
$statsPending = $null
$rateStatus = 'waiting'  # waiting / live / missing，读取失败时不要画成真实的 0 B/s

# ---- 延迟：优先让 sing-box 自己测；sing-box 没在跑（比如没开 TUN）就自己通过代理测 ----
Add-Type -AssemblyName System.Net.Http
$handler = New-Object System.Net.Http.HttpClientHandler
$handler.UseProxy = $false
$http = [System.Net.Http.HttpClient]::new($handler)
$http.Timeout = [TimeSpan]::FromSeconds(8)

$testUrl  = 'https://www.google.com/generate_204'
$delayUrl = "http://127.0.0.1:$ApiPort/proxies/proxy/delay?url=$([uri]::EscapeDataString($testUrl))&timeout=5000"

# 自己测：请求一次、掐表。计时放在 C# 里做，因为气泡每秒才看一次结果，在 PowerShell 这边掐表只能精确到秒
Add-Type -ReferencedAssemblies System.Net.Http -TypeDefinition @'
using System.Diagnostics;
using System.Net.Http;
using System.Threading.Tasks;
public static class DelayProbe {
    public static async Task<long> Measure(HttpClient client, string url) {
        var sw = Stopwatch.StartNew();
        using (var resp = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false)) {
            resp.EnsureSuccessStatusCode();     // 不是 2xx 就算失败
        }
        return sw.ElapsedMilliseconds;
    }
    // 复用连接的延迟：先请求一次把连接建好（不计时），再在同一条连接上计时第二次
    public static async Task<long> MeasureWarm(HttpClient client, string url) {
        using (var first = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false)) {
            first.EnsureSuccessStatusCode();
        }
        return await Measure(client, url).ConfigureAwait(false);
    }
}
'@
$probeHandler = New-Object System.Net.Http.HttpClientHandler
$probeHandler.Proxy    = New-Object System.Net.WebProxy("http://127.0.0.1:$V2Port")
$probeHandler.UseProxy = $true
$httpProbe = [System.Net.Http.HttpClient]::new($probeHandler)
$httpProbe.Timeout = [TimeSpan]::FromSeconds(6)
$httpProbe.DefaultRequestHeaders.ConnectionClose = $true    # 每次都新建连接，跟 sing-box 的测法一样（"新建连接"延迟）

# 复用连接的延迟（跟 v2rayN 列表里的数字接近）：连接保持不断，只算一个来回。只用来显示，不影响掉线判断
$warmHandler = New-Object System.Net.Http.HttpClientHandler
$warmHandler.Proxy    = New-Object System.Net.WebProxy("http://127.0.0.1:$V2Port")
$warmHandler.UseProxy = $true
$httpWarm = [System.Net.Http.HttpClient]::new($warmHandler)
$httpWarm.Timeout = [TimeSpan]::FromSeconds(6)
$warmTask      = $null
$warmCountdown = 5         # 启动 5 秒后测第一次，之后每 10 秒一次
$warmMs        = $null

$delayTask      = $null    # 正在进行的那次测试（"订单号"），没有就是 $null
$delayKind      = 'api'    # 这次是谁测的：api = sing-box 测的，self = 自己测的
$delayCountdown = 0        # 还剩几秒发起下一次，0 = 马上测
$lastMs         = $null    # 最近一次测到的延迟；测不通时是 $null

# ---- 直连检测：不指定代理，直接问 Cloudflare"你看我在哪" ----
# 代理正常时流量会被 TUN 接走 → 看到的是节点的国家；要是看到 CN，说明有流量在用中国 IP 直连
$leakTask      = $null
$leakCountdown = 3
$leakCN        = $false    # 当前是不是检测到了中国 IP
$leakLine      = '检测中...'

# ---- 掉线提醒：状态机 ----
$tunMode     = $V2Tun       # v2rayN 开着 TUN 的话，TUN 网卡也必须在（common.ps1 从 v2rayN 设置里读的）
$netState    = 'unknown'    # unknown / ok / down
$stateSince  = Get-Date     # 当前状态从什么时候开始
$failStreak  = 0            # 连续测不通几次了
$missingSecs = 0            # 核心进程连续不见了几秒
$missingText = ''           # 哪几个进程不见了
$tunGoneSecs = 0            # TUN 网卡连续不见了几秒
$downSince   = $null        # 什么时候开始断的
$downSilent  = $false       # 这次掉线发生在启动宽限期里、没弹通知 → 恢复时也别弹

# ---- 模式：proxy（代理）/ direct（直连，打游戏用）----
# mode.ps1 和 auto-proxy.ps1 会把当前模式写进 mode.txt（路径 $ModeFile 在 common.ps1 里），气泡每秒看一眼
$appMode        = 'proxy'
$modeChangedAt  = Get-Date
$sensitiveNames = @()       # 名单里的进程名（从 sensitive-apps.txt 读）
$sensitiveSeen  = @()       # 直连模式下，上一次看到开着的敏感程序
$watchCountdown = 0

# 名单 → 进程名（只要文件名，比如 claude、chrome）
function Get-SensitiveNames {
    @(Get-Content (Join-Path $PSScriptRoot 'sensitive-apps.txt') -Encoding UTF8 -ErrorAction SilentlyContinue |
      ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') } |
      ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) } | Select-Object -Unique)
}
function Get-RunningSensitive {
    $names = Get-SensitiveNames
    if ($names.Count -eq 0) { return @() }
    @(Get-Process -Name $names -ErrorAction SilentlyContinue)
}

# 切换模式时，把状态清干净
function Enter-Mode($m) {
    $script:appMode       = $m
    $script:modeChangedAt = Get-Date
    $script:statsPending = $null
    $script:rateStatus = 'waiting'
    if ($m -like 'direct*') {
        $script:sensitiveNames = @(Get-SensitiveNames)
        $script:sensitiveSeen  = @()
        $script:watchCountdown = 0
    } else {
        # 刚切回代理：v2rayN 正在启动，重置所有状态，并给 30 秒宽限期
        $script:startedAt   = Get-Date
        $script:netState    = 'unknown'; $script:stateSince = Get-Date
        $script:failStreak  = 0; $script:lastMs = $null; $script:warmMs = $null; $script:warmCountdown = 5
        $script:missingSecs = 0; $script:tunGoneSecs = 0
        $script:leakCN      = $false
        $script:lastUp      = -1; $script:lastDown = -1
        $script:delayCountdown = 3; $script:ipCountdown = 5; $script:leakCountdown = 8
        $script:downRate = 0; $script:upRate = 0
        $script:ksOn = $null; $script:ksCountdown = 0
        $script:leakLine='检测中…'; $script:locLine='出口查询中…'; $script:ipLine='--'
        $script:delayTask=$null; $script:warmTask=$null; $script:ipTask=$null; $script:leakTask=$null
    }
}

# 直连模式下每 2 秒看一眼：有没有名单里的程序被打开了
function Watch-Sensitive {
    $script:watchCountdown--
    if ($script:watchCountdown -gt 0) { return }
    $script:watchCountdown = 2
    $now = @()
    if ($script:sensitiveNames.Count -gt 0) {
        $now = @(Get-Process -Name $script:sensitiveNames -ErrorAction SilentlyContinue | ForEach-Object ProcessName | Select-Object -Unique)
    }
    $new = @($now | Where-Object { $script:sensitiveSeen -notcontains $_ })
    if ($new.Count -gt 0) {
        Show-Toast '⚠ 直连模式下打开了敏感程序' "$($new -join '、') 已被防火墙封锁、连不了网。要用它的话，先右键气泡切回代理"
    }
    $script:sensitiveSeen = $now
}

# 只有状态真的变了才动作，所以不会刷屏
function Set-NetState($newState, $reason) {
    if ($newState -eq $script:netState) { return }
    $oldState = $script:netState
    $script:netState   = $newState
    $script:stateSince = Get-Date
    if ($newState -eq 'down') {
        $script:downSince = Get-Date
        $justStarted = ((Get-Date) - $script:startedAt).TotalSeconds -lt 30
        $script:downSilent = ($oldState -eq 'unknown' -and $justStarted)
        if (-not $script:downSilent) {                               # 开机 / 刚切回代理那会儿由 auto-proxy 负责报告
            if ($script:ksOn) {
                Show-Toast '代理掉线了 ✗' "$reason。断网保护开着，直连已被拦住，中国 IP 漏不出去"
            } else {
                Show-Toast '⚠ 代理掉线，可能正在直连！' "$reason。断网保护是关着的，程序可能在用中国 IP 直连，赶紧处理" -Alarm
            }
        }
    } elseif ($newState -eq 'ok' -and $oldState -eq 'down') {
        if (-not $script:downSilent) {
            $secs = [int]((Get-Date) - $script:downSince).TotalSeconds
            Show-Toast '代理恢复了 ✓' "断了 $secs 秒，$reason"
        }
        $script:leakCountdown = 2                                    # 恢复后马上再查一次直连
    }
}

# ---- 出口 IP：通过代理问 ip.sb ----
$proxyHandler = New-Object System.Net.Http.HttpClientHandler
$proxyHandler.Proxy = New-Object System.Net.WebProxy("http://127.0.0.1:$V2Port")
$proxyHandler.UseProxy = $true
$httpViaProxy = [System.Net.Http.HttpClient]::new($proxyHandler)
$httpViaProxy.Timeout = [TimeSpan]::FromSeconds(10)

# 国家代码 → 中文名
$countryNames = @{
    KR = '韩国'; JP = '日本'; US = '美国'; HK = '香港'; TW = '台湾'
    SG = '新加坡'; GB = '英国'; DE = '德国'; FR = '法国'; CA = '加拿大'
    CN = '中国'; RU = '俄罗斯'; AU = '澳大利亚'; NL = '荷兰'
}

# ---- 检查更新：每天问一次 GitHub 最新发布的版本，只提醒、不自动安装 ----
# 为什么不自动安装：这套脚本是以管理员身份运行的，要是哪天仓库被人动了手脚，自动更新会把坏代码直接装到所有人电脑上
$updHandler = New-Object System.Net.Http.HttpClientHandler
$updHandler.Proxy    = New-Object System.Net.WebProxy("http://127.0.0.1:$V2Port")
$updHandler.UseProxy = $true
$httpUpdate = [System.Net.Http.HttpClient]::new($updHandler)
$httpUpdate.Timeout = [TimeSpan]::FromSeconds(15)
$httpUpdate.DefaultRequestHeaders.UserAgent.ParseAdd("$AppName/$AppVersion")   # GitHub 的接口要求必须带 User-Agent
$updateApi       = "https://api.github.com/repos/$RepoSlug/releases/latest"
$updateTask      = $null
$updateCountdown = 60      # 启动 1 分钟后查第一次（开机时代理可能还没好）
$updateVersion   = $null   # 发现的新版本号（比如 v1.1.0），没有新版本就是 $null
$updateNotified  = $null   # 这个版本已经弹过通知了，同一次运行里不重复弹

$ipTask      = $null
$ipCountdown = 0           # 0 = 一启动就查
$locLine     = '出口查询中...'
$ipLine      = '--'

# mode.txt 写入过程中可能暂时为空或被占用，等下一次有效值再切换
function Sync-Mode {
    try { $m=[IO.File]::ReadAllText($ModeFile).Trim() } catch { return }
    if ($m -in 'proxy','direct','direct-proxy' -and $m -ne $script:appMode) { Enter-Mode $m }
}

# 先取走已完成的任务再解析，坏响应也只处理一次，不拖住后面的检查
function Receive-Delay {
    $task=$script:delayTask
    $script:delayTask=$null
    $ms=$null
    if ($task.Status -eq 'RanToCompletion') {
        try {
            $value=if ($script:delayKind -eq 'api') {
                ($task.Result | ConvertFrom-Json -ErrorAction Stop).delay
            } else { $task.Result }
            if (($value -is [int] -or $value -is [long]) -and $value -ge 0 -and $value -le [int]::MaxValue) {
                $ms=[int]$value
            }
        } catch { $ms=$null }
    }
    $script:lastMs=$ms
    $script:delayCountdown=4
    if ($null -eq $ms) {
        $script:failStreak++
        if ($script:failStreak -ge 2) { Set-NetState 'down' '连续 2 次未能测得延迟' }
        return
    }
    $script:failStreak=0
    if ($script:missingSecs -eq 0 -and $script:tunGoneSecs -eq 0) { Set-NetState 'ok' "现在延迟 $ms 毫秒" }
    if ($script:netState -ne 'down') { $script:delayCountdown=8 }
}

function Receive-Location {
    $task=$script:ipTask
    $script:ipTask=$null
    $script:ipCountdown=30
    $script:locLine='出口查询失败'
    $script:ipLine='--'
    if ($task.Status -ne 'RanToCompletion') { return }
    try {
        $geo=$task.Result | ConvertFrom-Json -ErrorAction Stop
        $parsed=$null
        if ($geo.ip -isnot [string] -or $geo.ip -notmatch '[.:]' -or
            ![Net.IPAddress]::TryParse($geo.ip,[ref]$parsed)) { return }
        $country=if ($geo.country_code) { $countryNames[[string]$geo.country_code] }
        if (!$country) { $country=$geo.country }
        $place=(@($country,$geo.city) | Where-Object { $_ -is [string] -and $_.Trim() }) -join ' · '
        $script:locLine=if ($place) { $place } else { '出口位置未知' }
        $script:ipLine=$parsed.ToString()
        $script:ipCountdown=1800
    } catch { return }
}

function Receive-Traffic {
    $task=$script:statsPending
    $script:statsPending=$null
    $script:rateStatus='missing'
    if ($task.Status -ne 'RanToCompletion') { return }
    try {
        $proxyStats=($task.Result | ConvertFrom-Json -ErrorAction Stop).stats.outbound.proxy
        foreach ($n in $proxyStats.uplink,$proxyStats.downlink) {
            if (($n -isnot [int] -and $n -isnot [long]) -or $n -lt 0) { return }
        }
        $up=[long]$proxyStats.uplink
        $down=[long]$proxyStats.downlink
    } catch { return }
    $sec=$speedClock.Elapsed.TotalSeconds
    $speedClock.Restart()
    # 任一计数器归零都可能是重启，旧请求的出口不能再覆盖新结果
    if ($up -lt $script:lastUp -or $down -lt $script:lastDown) {
        $script:ipTask=$null; $script:ipCountdown=3
        $script:locLine='出口查询中…'; $script:ipLine='--'
        $script:rateStatus='waiting'
    } elseif ($script:lastUp -ge 0 -and $sec -gt 0) {
        $dUp=$up-$script:lastUp
        $dDown=$down-$script:lastDown
        $script:sessionUp+=$dUp
        $script:sessionDown+=$dDown
        if ($sec -le 5) {
            $script:upRate=$dUp/$sec
            $script:downRate=$dDown/$sec
            $script:rateStatus='live'
        } else { $script:rateStatus='waiting' }
    } else { $script:rateStatus='waiting' }
    $script:lastUp=$up; $script:lastDown=$down
}

function Update-Network {
    Sync-Mode
    if ($script:appMode -like 'direct*') {
        # 直连模式：不测代理、不报掉线；最严格那档还要盯着名单里的程序有没有被打开
        if ($script:appMode -eq 'direct') { Watch-Sensitive }
        return
    }

    # ⓪ 进程和 TUN 网卡还在不在（每秒看一次）
    # 必须在：v2rayN 本体 + 至少一个核心；开着 TUN 的话 sing-box 必须在（v2rayN 用它开 TUN）
    $running = @(Get-Process -Name v2rayN, xray, sing-box, mihomo -ErrorAction SilentlyContinue | ForEach-Object ProcessName)
    $missing = @()
    if ($running -notcontains 'v2rayN') { $missing += 'v2rayN' }
    if ($tunMode) { if ($running -notcontains 'sing-box') { $missing += 'sing-box' } }
    elseif (@($running | Where-Object { $_ -ne 'v2rayN' }).Count -eq 0) { $missing += '代理核心' }
    if ($missing.Count -gt 0) { $script:missingSecs++ } else { $script:missingSecs = 0 }
    $script:missingText = $missing -join '、'
    if ($script:missingSecs -eq 4) { Set-NetState 'down' "进程不见了：$($script:missingText)" }

    if ($tunMode) {
        $tunUp = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
                 Where-Object { $_.Name -eq $TunName -and $_.OperationalStatus -eq 'Up' }
        if ($tunUp) { $script:tunGoneSecs = 0 } else { $script:tunGoneSecs++ }
        if ($script:tunGoneSecs -eq 4) { Set-NetState 'down' 'TUN 网卡不见了' }
    }

    # ⓪b 断网保护开没开（每 5 秒读一次）
    $script:ksCountdown--
    if ($script:ksCountdown -le 0) {
        $now = Get-KillSwitchOn
        $settled = ((Get-Date) - $script:modeChangedAt).TotalSeconds -gt 20     # 刚切过模式，保护跟着变是正常的，不提示
        if ($script:ksOn -ne $null -and $now -ne $script:ksOn -and $settled) {
            if ($now) { Show-Toast '断网保护已开启 ✓' '代理断了也不会用中国 IP 直连出去' }
            else      { Show-Toast '断网保护已关闭 ⚠' '代理一旦掉线就会直连，用完记得打开（外圈变成虚线了）' }
        }
        $script:ksOn = $now
        $script:ksCountdown = 5
    }

    # ① 只在拿到新数据时采样，超时、休眠和重启都不复用上一次的速度
    if ($null -ne $script:statsPending -and $script:statsPending.IsCompleted) {
        Receive-Traffic
    } elseif ($speedClock.Elapsed.TotalSeconds -gt 3) {
        $script:rateStatus='missing'
    } else { $script:rateStatus='waiting' }
    if ($null -eq $script:statsPending) { $script:statsPending=$http.GetStringAsync($statsUrl) }

    # ② 延迟：上一次已经测完、倒计时也到了，就"下单"（马上返回，不等结果）
    if ($script:delayTask -eq $null) {
        $script:delayCountdown--
        if ($script:delayCountdown -le 0) {
            if (Test-Listening $ApiPort) {
                $script:delayKind = 'api'                                         # sing-box 在：让它测
                $script:delayTask = $http.GetStringAsync($delayUrl)
            } else {
                $script:delayKind = 'self'                                        # 不在：自己通过代理测
                $script:delayTask = [DelayProbe]::Measure($httpProbe, $testUrl)
            }
        }
    }

    if ($null -ne $script:delayTask -and $script:delayTask.IsCompleted) { Receive-Delay }

    # ③b 复用连接的延迟：每 10 秒测一次，只用来显示
    if ($script:warmTask -eq $null) {
        $script:warmCountdown--
        if ($script:warmCountdown -le 0) {
            $script:warmTask = [DelayProbe]::MeasureWarm($httpWarm, $testUrl)
        }
    } elseif ($script:warmTask.IsCompleted) {
        if ($script:warmTask.Status -eq 'RanToCompletion') { $script:warmMs = $script:warmTask.Result }
        else                                               { $script:warmMs = $null }
        $script:warmTask = $null
        $script:warmCountdown = 10
    }

    # ④ 出口 IP：倒计时到了就"下单"
    if ($script:ipTask -eq $null) {
        $script:ipCountdown--
        if ($script:ipCountdown -le 0) {
            $script:ipTask = $httpViaProxy.GetStringAsync('https://api.ip.sb/geoip')
        }
    }

    if ($null -ne $script:ipTask -and $script:ipTask.IsCompleted) { Receive-Location }

    # ⑥ 直连检测：每 20 秒一次
    # 没开 TUN 时不测：那样只有走系统代理的程序才走代理，这个检测本身就是直连的，一定会看到 CN（误报）
    if (-not $tunMode) {
        $script:leakLine = '没开 TUN，不检测'
    } elseif ($script:leakTask -eq $null) {
        $script:leakCountdown--
        if ($script:leakCountdown -le 0) {
            # 用域名不用 1.1.1.1：有些宽带（比如移动）直连 1.1.1.1 根本不通，真漏了也只会显示"连不上"，报不出 CN
            $script:leakTask = $http.GetStringAsync('https://www.cloudflare.com/cdn-cgi/trace')
        }
    }
    if ($script:leakTask -ne $null -and $script:leakTask.IsCompleted) {
        if ($script:leakTask.Status -eq 'RanToCompletion') {
            $loc = ([regex]::Match($script:leakTask.Result, '(?m)^loc=(\w+)')).Groups[1].Value
            if ($loc -eq 'CN') {
                $script:leakLine = 'CN · 检测到中国 IP 直连'
                if (-not $script:leakCN) {
                    Show-Toast '⚠ 出口是中国 IP！' '有流量正在用中国 IP 直连出去。先别用 Claude 等账号，检查 v2rayN 和 TUN' -Alarm
                }
                $script:leakCN = $true
            } else {
                $script:leakLine = if ($loc) { "$loc · 未检测到直连" } else { '结果未知' }
                $script:leakCN = $false
            }
        } else {
            $script:leakLine = '暂时无法连接检测站点'
            $script:leakCN = $false
        }
        $script:leakTask = $null
        $script:leakCountdown = 20
    }

    # ⑦ 检查更新：每天一次（直连模式在上面就 return 了，不会查）
    if ($CheckUpdate) {
        if ($script:updateTask -eq $null) {
            $script:updateCountdown--
            if ($script:updateCountdown -le 0) {
                $script:updateTask = $httpUpdate.GetStringAsync($updateApi)
            }
        } elseif ($script:updateTask.IsCompleted) {
            $script:updateCountdown = 3600                               # 没查到（代理断了、还没发布过版本）：1 小时后再试
            if ($script:updateTask.Status -eq 'RanToCompletion') {
                $script:updateCountdown = 86400                          # 查到了：明天再查
                try {
                    $tag    = ($script:updateTask.Result | ConvertFrom-Json).tag_name
                    $latest = [version]($tag -replace '^[vV]', '')       # "v1.1.0" → 1.1.0，[version] 会按数字比大小（1.10 > 1.9）
                    if ($latest -gt [version]$AppVersion) {
                        $script:updateVersion = $tag
                        if ($script:updateNotified -ne $tag) {
                            Show-Toast "有新版本 $tag ⬆" "你现在是 v$AppVersion。右键气泡 →「查看新版本」，看看改了什么再决定要不要更新"
                            $script:updateNotified = $tag
                        }
                    } else {
                        $script:updateVersion = $null
                    }
                } catch { }                                              # 版本号格式看不懂就当没有
            }
            $script:updateTask = $null
        }
    }

}

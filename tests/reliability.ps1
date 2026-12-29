# Windows PowerShell 5.1 / STA，只喂本地样本，不访问网络或启动计划任务
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$root\bubble.ps1" -NoRun
function Assert-Result($ok,$why) { if (!$ok) { throw "检查失败 $why" } }
function Answer($json) { [Threading.Tasks.Task]::FromResult($json) }
function Counters($up,$down) {
    $script:statsPending=Answer ('{"stats":{"outbound":{"proxy":{"uplink":'+$up+',"downlink":'+$down+'}}}}')
    Receive-Traffic
    Save-RateSample
}
$notifications=@()
function Show-Toast($title,$text,[switch]$Alarm) { $script:notifications+=$title }

# 无效的完成任务撤掉后，下一次探测仍能继续
$ksOn=$true
foreach ($json in '<html>error</html>','{}','{"ip":"not an ip"}') {
    $ipTask=Answer $json
    Receive-Location
    Assert-Result ($null -eq $ipTask -and $ipCountdown -eq 30 -and $ipLine -eq '--') '坏响应重试'
}
$ipTask=Answer '{"ip":"2001:db8::1"}'
Receive-Location
Assert-Result ($ipLine -eq '2001:db8::1' -and $locLine -eq '出口位置未知') 'IPv6 和缺少位置'
$ipTask=Answer '{"ip":"203.0.113.8","country_code":"JP","city":"东京"}'
Receive-Location
Assert-Result ($ipLine -eq '203.0.113.8' -and $locLine -eq '日本 · 东京') '重试成功'
$delayKind='api'; $delayTask=Answer '{}'; Receive-Delay
Assert-Result ($netState -eq 'unknown' -and $null -eq $delayTask -and $failStreak -eq 1) '缺少延迟字段'
$delayTask=Answer '{"delay":70}'; Receive-Delay
Assert-Result ($netState -eq 'ok' -and $lastMs -eq 70 -and !$failStreak) '恢复有效延迟'
foreach ($json in 'not-json','{"delay":-20}','{"delay":"oops"}') {
    $delayTask=Answer $json
    Receive-Delay
}
Assert-Result ($netState -eq 'down' -and $notifications.Count -eq 1) '连续无效只告警一次'
$delayKind='self'; $delayTask=Answer ([long]72); Receive-Delay
Assert-Result ($lastMs -eq 72 -and $netState -eq 'ok' -and $notifications.Count -eq 2) '恢复通知'

# 空模式文件与暂时的读失败不改变当前模式
$modeFile=[IO.Path]::GetTempFileName()
try {
    $appMode='direct'
    Sync-Mode
    Assert-Result ($appMode -eq 'direct') '空文件'
    [IO.File]::WriteAllText($modeFile,'incomplete'); Sync-Mode
    Assert-Result ($appMode -eq 'direct') '非法模式'
    [IO.File]::WriteAllText($modeFile,'proxy'); Sync-Mode
    Assert-Result ($appMode -eq 'proxy') '恢复代理模式'
} finally { [IO.File]::Delete($modeFile) }

Counters 4294967296 5300000000
Assert-Result ($samples.Count -eq 0 -and $rateStatus -eq 'waiting') '初始基线不能算成速度'
Counters 4294967296 5300000000
Update-Views; Update-Desktop; Update-Panel
Assert-Result ($samples.Count -eq 1 -and $d.DownSpeed.Text -eq '0') '真实零流量'
Counters 4294967346 5300000500
$statsPending=Answer '{}'
Receive-Traffic
Save-RateSample
Update-Views; Update-Desktop; Update-Panel
Assert-Result ($samples.Count -eq 2 -and $d.DownSpeed.Text -eq '—' -and $b.Up.Text -eq '—') '丢失样本不补零'
Counters 4294967446 5300000800
Counters 4294967496 5300000900
Update-Views; Update-Desktop; Update-Panel
Assert-Result ($sessionDown -eq 900 -and $sessionUp -eq 200) '累计值只计算真实差额'
Assert-Result ($d.DownLine.Data.Figures.Count -eq 2 -and $b.UpLine.Data.Figures.Count -eq 2) '中断的地方留空'
$ipLine='203.0.113.4'; $ipTask=Answer '{"ip":"203.0.113.5"}'
Counters 4294967546 5
Assert-Result ($ipLine -eq '--' -and $null -eq $ipTask -and $ipCountdown -eq 3 -and $samples.Count -eq 4) '下行重置使旧的出口查询失效'

$primary=[pscustomobject]@{Device='A';Primary=$true;Left=0;Top=30;Width=1400;Height=900}
$secondary=[pscustomobject]@{Device='B';Primary=$false;Left=-1280;Top=-100;Width=1280;Height=720}
$layout=@($primary,$secondary)
$anchor=Get-BubbleAnchor $layout -1150 228 122
$p=Get-BubblePosition $layout $anchor 122
Assert-Result ($anchor.Device -eq 'B' -and [math]::Abs($p.Left+1150) -lt .001 -and [math]::Abs($p.Top-228) -lt .001) '负坐标副屏位置'
$p=Get-BubblePosition @($primary) $anchor 145
Assert-Result ($p.Left -ge 0 -and $p.Top -ge 30 -and $p.Left -le 1255 -and $p.Top -le 785) '拔屏后回主屏'
$edge=Get-BubbleAnchor $layout 1600 1120 140
$p=Get-BubblePosition $layout $edge 150
Assert-Result ($p.Left -eq 1250 -and $p.Top -eq 780) '改变大小后限制在工作区内'
Write-Output 'PASS: invalid responses, recovery, mode, counters, gaps, multi-monitor bounds'

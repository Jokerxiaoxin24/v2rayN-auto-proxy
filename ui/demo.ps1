# 预览仅用本地示例数据，无网络探测、通知或模式切换
$netState='ok'; $appMode='proxy'; $ksOn=$true; $leakCN=$false; $failStreak=0
$missingText=''; $tunGoneSecs=0; $sensitiveNames=@(); $sensitiveSeen=@()
$stateSince=(Get-Date).AddMinutes(-87); $modeChangedAt=$stateSince
$locLine='日本 · 东京'; $ipLine='203.0.113.8'; $leakLine='JP · 未检测到直连'
$lastMs=328; $warmMs=86; $updateVersion=$null
$sessionDown=2.13GB; $sessionUp=.23GB
$seed=[Random]::new(26)
$demoStep=0
function Update-Demo([DateTime]$at) {
    $script:demoStep++
    $t=$script:demoStep
    $amplitude=[math]::Pow([math]::Sin($t*.145),2)
    $script:downRate=1MB*(1.8+7*$amplitude+3*[math]::Sin($t*.32)+2.2*$seed.NextDouble())
    $script:downRate=[math]::Max(.35MB,$script:downRate)
    $script:upRate=1MB*(.21+1.46*[math]::Pow([math]::Sin($t*.165),2)+.65*$seed.NextDouble())
    Add-Sample $at $script:downRate $script:upRate
}
$now=Get-Date
for ($index=299; $index -ge 0; $index--) { Update-Demo $now.AddSeconds(-$index) }

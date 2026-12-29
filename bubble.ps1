# 桌面版入口，计划任务沿用 bubble.ps1
[CmdletBinding()]
param([switch]$Preview,[switch]$Open,[switch]$NoRun)

$ErrorActionPreference='Stop'
. "$PSScriptRoot\common.ps1"
$ui = Join-Path $PSScriptRoot 'ui'
if (!$Preview -and !$NoRun) {
    $mutex = [Threading.Mutex]::new($false, "Local\$AppName-bubble")
    try { $gotLock=$mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $gotLock=$true }
    if (!$gotLock) {
        if ($Open) {
            try {
                $signal=[Threading.EventWaitHandle]::OpenExisting("Local\$AppName-show")
                [void]$signal.Set(); $signal.Dispose()
            } catch { Write-Warning '已有旧版气泡在运行' }
        }
        return
    }
    $showSignal=[Threading.EventWaitHandle]::new($false,'AutoReset',"Local\$AppName-show")
}
Add-Type -AssemblyName PresentationFramework
$startedAt=Get-Date
. "$ui\helpers.ps1"
. "$ui\placement.ps1"
. "$ui\theme.ps1"
. "$ui\chart.ps1"
. "$ui\state.ps1"
. "$ui\events.ps1"

# 飞窗与主窗口分别用 $b 和 $d 按 XAML 控件名访问
$styles=[Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText("$ui\Styles.xaml"))
$b=@{}; $d=@{}
$window=Read-View Bubble $b
$main=Read-View Desktop $d
$panel=$b.Panel; $ring=$b.Ring; $glow=$ring.Effect; $hoverScale=$b.Root.RenderTransform
$panel.PlacementTarget=$ring
. "$ui\motion.ps1"
. "$ui\actions.ps1"
if ($Preview) {
    . "$ui\demo.ps1"
    $d.Mode.IsEnabled=$false; $d.Demo.Visibility='Visible'
    $d.SaveHint.Text='预览模式下不保存外观设置'
} else { . "$PSScriptRoot\monitor.ps1" }
Sync-Preferences
Set-Portrait
Add-Marks $b.TickRing 41 '#FFE9AF'
. "$ui\interaction.ps1"
Update-Views
Record-Changes

function Update-Session {
    if ($Preview) { Update-Demo (Get-Date) }
    else {
        $before=$script:appMode
        Update-Network
        if ($before -ne $script:appMode) {
            $samples.Clear()
            $script:frozen=$null
        }
        if ($script:appMode -notlike 'direct*') { Save-RateSample }
    }
    Update-Views
    Record-Changes
    if ($showSignal -and $showSignal.WaitOne(0)) { Show-Desktop }
}
if ($NoRun) { return }
$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[TimeSpan]::FromSeconds(1)
$timer.Add_Tick({
    try {
        Update-Session
        $script:tickError=$false
    }
    catch {
        if (!$script:tickError) {
            $script:tickError=$true
            $b.Label.Text='!'
            $ring.Stroke='#FF5A79'
            $d.State.Text='刷新失败'
            Write-EventLine '刷新失败，正在重试' Bad
            Write-Warning $_.Exception.Message
        }
    }
})
try {
    $timer.Start()
    $layoutTimer.Start()
    $window.Show()
    if ($Open -or $Preview) { Show-Desktop }
    [Windows.Threading.Dispatcher]::Run()
} finally {
    $timer.Stop()
    $layoutTimer.Stop(); $hoverTimer.Stop()
    if ($saveTimer.IsEnabled) { Save-Preferences }
    if (!$Preview) {
        foreach ($client in $http,$httpWarm,$httpProbe,$httpViaProxy,$httpUpdate) { if ($client) { $client.Dispose() } }
        $showSignal.Dispose()
        $mutex.ReleaseMutex(); $mutex.Dispose()
    }
}

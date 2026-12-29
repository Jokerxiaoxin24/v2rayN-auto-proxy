# 用屏幕的可用区域（扣掉任务栏）记录相对位置，换分辨率仍然靠近原来的边
Add-Type -AssemblyName System.Windows.Forms
function Get-BubbleScreens {
    $scale=[Windows.Forms.Screen]::PrimaryScreen.Bounds.Width / [Windows.SystemParameters]::PrimaryScreenWidth
    foreach ($screen in [Windows.Forms.Screen]::AllScreens) {
        $r=$screen.WorkingArea
        if ($r.Width -gt 0 -and $r.Height -gt 0) {
            [pscustomobject]@{
                Device=$screen.DeviceName; Primary=$screen.Primary
                Left=$r.Left/$scale; Top=$r.Top/$scale
                Width=$r.Width/$scale; Height=$r.Height/$scale
            }
        }
    }
}
function Get-BubbleAnchor($screens,[double]$left,[double]$top,[double]$size) {
    $best=[double]::PositiveInfinity
    $anchor=$null
    foreach ($s in $screens) {
        $w=[Math]::Max(1.0,$s.Width-$size)
        $h=[Math]::Max(1.0,$s.Height-$size)
        $x=[Math]::Max(0.0,[Math]::Min($w,$left-$s.Left))
        $y=[Math]::Max(0.0,[Math]::Min($h,$top-$s.Top))
        $dx=$s.Left+$x-$left; $dy=$s.Top+$y-$top
        $distance=$dx*$dx+$dy*$dy
        if ($distance -lt $best) {
            $anchor=@{ Device=$s.Device; X=$x/$w; Y=$y/$h }
            $best=$distance
        }
    }
    return $anchor
}
function Get-BubblePosition($screens,$anchor,[double]$size) {
    $target=$screens | Where-Object { $_.Device -eq $anchor.Device } | Select-Object -First 1
    if (!$target) { $target=$screens | Where-Object Primary | Select-Object -First 1 }
    if (!$target) { $target=$screens | Select-Object -First 1 }
    if (!$target) { return }
    $w=[math]::Max(0.0,$target.Width-$size)
    $h=[math]::Max(0.0,$target.Height-$size)
    $x=[math]::Max(0.0,$w-10); $y=[math]::Max(0.0,$h-10)
    if ($anchor) {
        $x=$w*$anchor.X; $y=$h*$anchor.Y
    }
    return @{ Left=$target.Left+$x; Top=$target.Top+$y }
}
function Restore-BubblePosition {
    if ($NoRun -and $window.IsVisible) { return }
    $pos=Get-BubblePosition @(Get-BubbleScreens) $look.Anchor $window.Width
    if ($pos) { $window.Left=$pos.Left; $window.Top=$pos.Top }
}
function Save-BubblePosition {
    $look.Anchor=Get-BubbleAnchor @(Get-BubbleScreens) $window.Left $window.Top $window.Width
    Restore-BubblePosition
    $saveTimer.Stop(); $saveTimer.Start()
}
# 偶尔检查工作区，拔掉外接屏后把气泡带回，保留原屏的位置供重新连接时恢复
$layoutTimer=[Windows.Threading.DispatcherTimer]::new()
$layoutTimer.Interval=[TimeSpan]::FromSeconds(8)
function Get-ScreenLayoutKey {
    (@(Get-BubbleScreens) | ForEach-Object { "$($_.Device),$($_.Primary),$($_.Left),$($_.Top),$($_.Width),$($_.Height)" }) -join '|'
}
$layoutKey=Get-ScreenLayoutKey
$layoutTimer.Add_Tick({
    if ($script:dragging) { return }
    $key=Get-ScreenLayoutKey
    if ($key -and $key -ne $script:layoutKey) {
        $panel.IsOpen=$false
        Restore-BubblePosition
        $script:layoutKey=$key
    }
})

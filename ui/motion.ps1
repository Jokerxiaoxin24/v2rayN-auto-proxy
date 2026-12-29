# 让面板窗口对鼠标"透明"（鼠标直接穿过去）：面板只用来看，不需要点。
# 面板四周有一圈画阴影用的透明边，会盖住气泡边缘一小条；不透明的话，鼠标停在那一条上就会
# "进了面板 = 离开了气泡" → 面板收起 → 又回到气泡 → 面板打开……来回闪。
Add-Type -Namespace Native -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
[DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
'@
$panel.Add_Opened({
    $src = [System.Windows.PresentationSource]::FromVisual($panel.Child)    # 面板是一个单独的小窗口，拿到它的句柄
    if ($src) {
        $ex = [Native.Win]::GetWindowLong($src.Handle, -20)                    # -20 = 扩展样式
        [void][Native.Win]::SetWindowLong($src.Handle, -20, ($ex -bor 0x20 -bor 0x80000))   # 0x20 = 鼠标穿透，0x80000 = 分层窗口
    }
})

# ---- 小动画 ----
# 悬停时轻轻放大一点
function Start-Scale($to) {
    $anim = New-Object System.Windows.Media.Animation.DoubleAnimation
    $anim.To       = $to
    $anim.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(150))
    $hoverScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $anim)
    $hoverScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $anim)
}
# 危险时外圈的光"呼吸"：亮度和光晕大小一起一涨一落
$breathing = $false
function Start-Breathing {
    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fade.From           = 0.2
    $fade.To             = 1.0
    $fade.Duration       = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(700))
    $fade.AutoReverse    = $true
    $fade.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $grow = $fade.Clone()            # 同样的节奏，只改起止值
    $grow.From = 4
    $grow.To   = 32
    $glow.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::OpacityProperty, $fade)
    $glow.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::BlurRadiusProperty, $grow)
}
function Stop-Breathing {
    $glow.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::OpacityProperty, $null)
    $glow.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::BlurRadiusProperty, $null)
    $glow.Opacity    = 0.68
    $glow.BlurRadius = 14
}

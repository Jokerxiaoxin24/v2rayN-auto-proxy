# 颜色集中在这里，WPF 的动态资源会让三个界面一起换色
$palette = @{
    Day = @{
        Paper='#FBFCFF'; Surface='#FFFFFF'; Soft='#EBF0FF'; Line='#DEE5F5'
        Ink='#273456'; Muted='#637294'; Accent='#5467BC'; Primary='#5368BF'; OnPrimary='#FFFFFF'
        Title='#35457D'; Gold='#C39551'; Face='#88FFFFFF'; Down='#506DEE'; Up='#168F8B'
        Good='#118360'; Warn='#A25803'; Bad='#CE3555'; CoverTop='#F1F5FF'; CoverMid='#D6E4FF'; CoverEnd='#EEF2FF'
    }
    Night = @{
        Paper='#19203A'; Surface='#222B49'; Soft='#303B62'; Line='#394568'
        Ink='#F0F4FF'; Muted='#B0BEDF'; Accent='#BCC6FF'; Primary='#A7B4FF'; OnPrimary='#19213D'
        Title='#F4F1FF'; Gold='#F3CA84'; Face='#5C162039'; Down='#92ADFF'; Up='#5FE0CF'
        Good='#6CE2B9'; Warn='#FFD786'; Bad='#FF889F'; CoverTop='#242844'; CoverMid='#6475A5'; CoverEnd='#222943'
    }
}
$uiDir = $PSScriptRoot
$preferenceFile = Join-Path (Split-Path $uiDir -Parent) 'appearance.json'
$defaultLook = @{ Theme='Day'; Size=86; Opacity=100; Hover=$true; Motion=$true; Private=$false; Anchor=$null }
$look = $defaultLook.Clone()
if ((Test-Path -LiteralPath $preferenceFile) -and !$Preview) {
    try {
        $saved = [IO.File]::ReadAllText($preferenceFile) | ConvertFrom-Json -ErrorAction Stop
        if ($saved.Theme -in 'Day','Night') { $look.Theme=[string]$saved.Theme }
        if ($saved.Size -ge 64 -and $saved.Size -le 116) { $look.Size=[int]$saved.Size }
        if ($saved.Opacity -ge 55 -and $saved.Opacity -le 100) { $look.Opacity=[int]$saved.Opacity }
        $pin=$saved.Anchor
        if ($pin.Device -is [string] -and $null -ne $pin.X -and $null -ne $pin.Y) {
            $px=$pin.X -as [double]; $py=$pin.Y -as [double]
            if ($px -ge 0 -and $px -le 1 -and $py -ge 0 -and $py -le 1) {
                $look.Anchor=@{ Device=$pin.Device; X=$px; Y=$py }
            }
        }
        foreach ($key in 'Hover','Motion','Private') { if ($saved.$key -is [bool]) { $look.$key=$saved.$key } }
    } catch { $look = $defaultLook.Clone() }
}
function Read-View([string]$file, $names) {
    $raw = [IO.File]::ReadAllText((Join-Path $uiDir "$file.xaml"))
    $view = [Windows.Markup.XamlReader]::Parse($raw)
    foreach ($match in [regex]::Matches($raw,'x:Name="(\w+)"')) {
        $key = $match.Groups[1].Value
        $names[$key] = $view.FindName($key)
        if ($null -eq $names[$key]) { throw "控件未找到 $key" }
    }
    return $view
}
function Set-Theme {
    $script:drawnFrame=$null
    $colors = $palette[$look.Theme]
    foreach ($hostView in $window,$main,$b.Flyout,$menu) {
        if ($hostView.Resources.MergedDictionaries.Count -eq 0) {
            $hostView.Resources.MergedDictionaries.Add($styles)
        }
        foreach ($key in $colors.Keys) {
            $brush = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]$colors[$key])
            $brush.Freeze()
            $hostView.Resources[$key]=$brush
        }
    }
    $paint=[Windows.Media.LinearGradientBrush]::new()
    $paint.StartPoint='0.5,0'; $paint.EndPoint='0.5,1'
    $paint.GradientStops.Add([Windows.Media.GradientStop]::new($colors.CoverTop,0))
    $paint.GradientStops.Add([Windows.Media.GradientStop]::new($colors.CoverMid,.43))
    $paint.GradientStops.Add([Windows.Media.GradientStop]::new($colors.CoverEnd,1))
    $d.Cover.Background = $paint
    foreach ($theme in 'Day','Night') {
        $d[$theme].BorderBrush=if ($look.Theme -eq $theme) { $main.Resources['Accent'] } else { $main.Resources['Line'] }
    }
    foreach ($channel in 'Down','Up') {
        $color = [Windows.Media.Color]$colors[$channel]
        $color.A=60
        $end=$color; $end.A=2
        $fade=[Windows.Media.LinearGradientBrush]::new($color,$end,90)
        $fade.Freeze()
        $b[$channel+'Area'].Fill=$fade; $d[$channel+'Area'].Fill=$fade
    }
    Add-Marks $d.Dial 75 $main.Resources['Gold']
    $night=$look.Theme -eq 'Night'
    if ($null -eq $script:portraitMask) { $script:portraitMask=$d.Portrait.OpacityMask }
    $d.Portrait.OpacityMask=if (!$night) { $script:portraitMask } else { $null }
    $d.Portrait.Opacity=if ($night) { .91 } else { 1 }
    $d.Portrait.Clip=if ($night) { [Windows.Media.EllipseGeometry]::new([Windows.Point]::new(168,168),168,168) } else { $null }
    $d.Portrait.RenderTransform=if ($night) { [Windows.Media.ScaleTransform]::new(.91,.91) } else { [Windows.Media.Transform]::Identity }
    $d.Rim.Visibility=if ($night -and $d.Portrait.Source) { 'Visible' } else { 'Collapsed' }
}
function Add-Marks($canvas,$radius,$brush) {
    $canvas.Children.Clear()
    for ($i=0; $i -lt 60; $i++) {
        $major=$i%5 -eq 0
        $length = if ($major) { $radius*.087 } else { $radius*.037 }
        $a = $i * [Math]::PI / 30
        $x=[Math]::Sin($a); $y=[Math]::Cos($a)
        $mark=[Windows.Shapes.Line]::new()
        $mark.X1=$radius+($radius-1)*$x; $mark.Y1=$radius-($radius-1)*$y
        $mark.X2=$mark.X1-$length*$x; $mark.Y2=$mark.Y1+$length*$y
        $mark.Stroke=$brush; $mark.StrokeThickness=if ($major) { 1.45 } else { .78 }
        $canvas.Children.Add($mark) | Out-Null
    }
}
function Set-Portrait([switch]$DefaultOnly) {
    # 生成公开截图时先清空所有个人图片，默认图缺失时也不泄露本地头像
    $b.Avatar.Fill=$null; $b.Mini.Fill=$null
    $d.Portrait.Source=$null; $main.Icon=$null; $window.Icon=$null
    $b.Placeholder.Visibility='Visible'; $d.Monogram.Visibility='Visible'
    $d.Rim.Visibility='Collapsed'
    foreach ($img in (Get-AvatarCandidates -DefaultOnly:$DefaultOnly)) {
        try {
            $bmp=[Windows.Media.Imaging.BitmapImage]::new()
            $bmp.BeginInit()
            $bmp.CreateOptions='IgnoreImageCache'
            $bmp.UriSource=[Uri]$img.FullName
            $bmp.CacheOption='OnLoad'; $bmp.DecodePixelWidth=850
            $bmp.EndInit(); $bmp.Freeze()
        } catch {
            Write-Warning "头像 $($img.Name) 无法读取，尝试下一张"
            continue
        }
        $face=[Windows.Media.ImageBrush]::new($bmp)
        $face.Stretch='UniformToFill'
        $face.Viewbox=[Windows.Rect]::new(.18,.022,.64,.64)
        $b.Avatar.Fill=$face
        $b.Mini.Fill=$face
        if ($look.Theme -eq 'Night') { $d.Rim.Visibility='Visible' }
        $d.Portrait.Source=$bmp
        $main.Icon=$bmp; $window.Icon=$bmp
        $b.Placeholder.Visibility='Collapsed'; $d.Monogram.Visibility='Collapsed'
        return
    }
}
function Set-BubbleSize {
    $side=$look.Size*122.0/86
    $window.Width=$side; $window.Height=$side
    Restore-BubblePosition
    $window.Opacity=$look.Opacity/100.0
    $d.SizeValue.Text="$($look.Size) px"; $d.OpacityValue.Text="$($look.Opacity)%"
}
function Sync-Preferences {
    $script:syncing=$true
    $d.Size.Value=$look.Size; $d.Opacity.Value=$look.Opacity
    $d.Hover.IsChecked=$look.Hover; $d.Motion.IsChecked=$look.Motion
    Set-Theme
    Set-BubbleSize
    $script:syncing=$false
}
# 拖动滑块只在停下后写一次磁盘
$saveTimer=[Windows.Threading.DispatcherTimer]::new()
$saveTimer.Interval=[TimeSpan]::FromMilliseconds(350)
function Save-Preferences {
    $saveTimer.Stop()
    if ($Preview) { return }
    try {
        $json=ConvertTo-Json $look -Compress
        [IO.File]::WriteAllText("$preferenceFile.tmp",$json)
        if ([IO.File]::Exists($preferenceFile)) { [IO.File]::Replace("$preferenceFile.tmp",$preferenceFile,[System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move("$preferenceFile.tmp",$preferenceFile) }
        $d.SaveHint.Text='更改已保存到本机'
    } catch { $d.SaveHint.Text='写入外观设置失败，本次修改只在当前运行期间生效' }
}
$saveTimer.Add_Tick({ Save-Preferences })
function Edit-Preferences([string]$key) {
    if ($script:syncing) { return }
    switch ($key) {
        'Day'   { $look.Theme='Day'; Set-Theme }
        'Night' { $look.Theme='Night'; Set-Theme }
        'Reset' {
            # 重置外观不取消用户主动选择的隐藏状态
            $privateMode=$look.Private
            $script:look=$defaultLook.Clone(); $look.Private=$privateMode
            Sync-Preferences
        }
        'Privacy' { $look.Private=!$look.Private }
        'Size'  { $look.Size=[int]$d.Size.Value; Set-BubbleSize }
        'Opacity' { $look.Opacity=[int]$d.Opacity.Value; Set-BubbleSize }
        default { $look[$key]=[bool]$d[$key].IsChecked }
    }
    $saveTimer.Stop(); $saveTimer.Start()
    Update-Views
}

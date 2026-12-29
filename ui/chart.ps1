# 图表使用带时间戳的样本，时停只保存快照，采样继续进行
$samples=[Collections.Generic.Queue[object]]::new()
$frozen=$null
$spanSeconds=60
$plotSamples=@()
$rateStatus='live'
$breakCurve=$false
$drawnFrame=$null
function Add-Sample($at,$down,$up) {
    # 时钟回拨时开始新一段，避免样本跑到刻度右侧
    if ($samples.Count -and $at -lt $script:sampleAt) { $samples.Clear() }
    $gap=$script:breakCurve -or ($samples.Count -and ($at-$script:sampleAt).TotalSeconds -gt 2.5)
    $samples.Enqueue([pscustomobject]@{At=$at;Down=[double]$down;Up=[double]$up;Gap=$gap})
    $script:sampleAt=$at; $script:breakCurve=$false
    while ($samples.Count -gt 300 -or ($samples.Count -and ($at-$samples.Peek().At).TotalSeconds -ge 300)) {
        [void]$samples.Dequeue()
    }
}
function Save-RateSample {
    if ($script:rateStatus -eq 'live') { Add-Sample (Get-Date) $downRate $upRate }
    else { $script:breakCurve=$true }
}
function Get-RateCaption {
    if ($script:rateStatus -eq 'missing') { return '网速统计暂不可用' }
    return '正在采集网速…'
}
function Set-Range($seconds) {
    $script:spanSeconds=$seconds
    Update-Chart
}
function Switch-Freeze {
    if ($null -eq $script:frozen) {
        if (!$samples.Count -or $script:appMode -like 'direct*') { return }
        $script:frozen=$samples.ToArray()
    } else { $script:frozen=$null }
    Update-Chart
}
function Set-Curve($view,[object[]]$points,[int]$seconds,[double]$width,[double]$height) {
    $peak=0.0
    foreach ($pt in $points) { $peak=[math]::Max($peak,[math]::Max($pt.Down,$pt.Up)) }
    $denominator=[math]::Max(1KB*1.0,$peak)
    foreach ($channel in 'Down','Up') {
        $line=$view[$channel+'Line']; $area=$view[$channel+'Area']; $tip=$view[$channel+'Tip']
        if (!$points.Count) {
            $line.Data=$null; $area.Data=$null
            if ($tip) { $tip.Visibility='Collapsed' }
            continue
        }
        $path=[Windows.Media.PathGeometry]::new()
        $start=$points[-1].At
        $previous=$null
        foreach ($pt in $points) {
            $x=[math]::Max(0.0,($width-4)*(1-($start-$pt.At).TotalSeconds/$seconds))+2
            $y=$height-3-($height-10)*$pt.$channel/$denominator
            $p=[Windows.Point]::new($x,$y)
            if ($null -eq $previous -or $pt.Gap) {
                $figure=[Windows.Media.PathFigure]::new()
                $figure.StartPoint=$p
                $path.Figures.Add($figure)
            }
            else {
                $mid=($previous.X+$x)/2
                $a=[Windows.Point]::new($mid,$previous.Y)
                $c=[Windows.Point]::new($mid,$y)
                $figure.Segments.Add([Windows.Media.BezierSegment]::new($a,$c,$p,$true))
            }
            $previous=$p
        }
        $solid=$path.Clone()
        foreach ($fill in $solid.Figures) {
            if (!$fill.Segments.Count) { continue }
            $last=$fill.Segments[$fill.Segments.Count-1].Point3
            $fill.Segments.Add([Windows.Media.LineSegment]::new([Windows.Point]::new($last.X,$height),$false))
            $fill.Segments.Add([Windows.Media.LineSegment]::new([Windows.Point]::new($fill.StartPoint.X,$height),$false))
            $fill.IsClosed=$true
        }
        $path.Freeze(); $solid.Freeze()
        $line.Data=$path; $area.Data=$solid
        if ($tip) {
            $tip.Visibility='Visible'
            [Windows.Controls.Canvas]::SetLeft($tip,$p.X-$tip.Width/2)
            [Windows.Controls.Canvas]::SetTop($tip,$p.Y-$tip.Height/2)
        }
    }
    return $peak
}
function Show-Reading([double]$x) {
    $points=$script:plotSamples
    if (!$points.Count) { Hide-Reading; return }
    $fromEnd=(1-($x-2)/516)*$script:spanSeconds
    $best=[double]::PositiveInfinity
    foreach ($pt in $points) {
        $s=($points[-1].At-$pt.At).TotalSeconds
        $gap=[Math]::Abs($s-$fromEnd)
        if ($gap -lt $best) { $best=$gap; $point=$pt; $mark=518-$s*516/$script:spanSeconds }
    }
    if ($best -gt 1.0) { Hide-Reading; return }
    [Windows.Controls.Canvas]::SetLeft($d.Cursor,$mark)
    $d.Reading.Text=@($point.At.ToString('HH:mm:ss'),"↓  $(Format-Speed $point.Down)","↑  $(Format-Speed $point.Up)") -join [Environment]::NewLine
    $d.Cursor.Visibility='Visible'; $d.Sample.Visibility='Visible'
    $d.Sample.Measure([Windows.Size]::new(200,112))
    $left=if ($mark -gt 340) { $mark-$d.Sample.DesiredSize.Width-12 } else { $mark+12 }
    [Windows.Controls.Canvas]::SetLeft($d.Sample,$left)
}
function Hide-Reading {
    $d.Sample.Visibility='Collapsed'; $d.Cursor.Visibility='Collapsed'
}
function Update-Chart {
    $direct=$script:appMode -like 'direct*'
    $paused=$null -ne $script:frozen
    # 时停时保留同一份图形，切换时间范围时才需要重新绘图
    if ($paused -and [object]::ReferenceEquals($script:drawnFrame,$script:frozen) -and $script:drawnRange -eq $script:spanSeconds) { return }
    $script:drawnFrame=$script:frozen
    $script:drawnRange=$script:spanSeconds
    $missing=!$paused -and !$direct -and $script:rateStatus -ne 'live'
    $points=if ($paused) { ,$script:frozen } else { ,$samples.ToArray() }
    $seconds=$script:spanSeconds
    $script:plotSamples=@($points | Where-Object { ($points[-1].At-$_.At).TotalSeconds -lt $seconds })
    $peak=Set-Curve $d $script:plotSamples $seconds 520 122
    $d.Freeze.IsEnabled=$points.Count -gt 0
    $d.FreezeName.Text=if ($paused) { '继续' } else { '时停' }
    $d.FreezeGlyph.Text=if ($paused) { [char]0xE768 } else { [char]0xE769 }
    $d.Freeze.ToolTip=if ($paused) { '回到实时网速' } else { '定住图表查看数值，监测继续运行' }
    $d.Empty.Text=if ($direct) { '直连模式下暂停网速统计' } elseif (!$points.Count) { Get-RateCaption } else { '' }
    $d.Peak.Text=if ($points.Count) {
        $caption=if ($paused) { "时停  $($points[-1].At.ToString('HH:mm:ss'))" } else { '实时' }
        if ($missing) { "$(Get-RateCaption)   ·   上次 $($points[-1].At.ToString('HH:mm:ss'))" }
        else { "$caption   ·   峰值 $(Format-Speed $peak)" }
    } else { '暂无采样' }
    foreach ($key in 'Down','Up') {
        $value=if (!$missing -and $points.Count) { Format-Speed $points[-1].$key } else { '—' }
        Set-Value $d ($key+'Speed') ($key+'Unit') $value
    }
    foreach ($key in 'Minute','Five') {
        $active=($key -eq 'Minute') -eq ($seconds -eq 60)
        $d[$key].Background=if ($active) { $main.Resources['Soft'] } else { [Windows.Media.Brushes]::Transparent }
        $d[$key].Foreground=if ($active) { $main.Resources['Accent'] } else { $main.Resources['Muted'] }
    }
    if ($d.ChartBox.IsMouseOver) { Show-Reading ([Windows.Input.Mouse]::GetPosition($d.Plot).X) }
    else { Hide-Reading }
}

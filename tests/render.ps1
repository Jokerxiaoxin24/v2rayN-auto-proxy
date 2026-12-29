# 用真实 WPF 控件离屏渲染，避免截到桌面或真实地址
function Export-View($element,[string]$file,$w,$h,$scale=1.5) {
    $element.Measure([Windows.Size]::new($w,$h))
    $element.Arrange([Windows.Rect]::new(0,0,$w,$h))
    $element.UpdateLayout()
    $image=[Windows.Media.Imaging.RenderTargetBitmap]::new([Math]::Ceiling($w*$scale),[Math]::Ceiling($h*$scale),96*$scale,96*$scale,[Windows.Media.PixelFormats]::Pbgra32)
    $image.Render($element)
    $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $stream=[IO.File]::Create((Join-Path (Get-Location) "preview/$file.png"))
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
}

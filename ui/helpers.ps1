# ---- 格式化小工具 ----
# 每秒多少字节 → 人看得懂的网速
function Format-Speed($bytesPerSec) {
    if ($bytesPerSec -ge 1MB)     { '{0:N1} MB/s' -f ($bytesPerSec / 1MB) }
    elseif ($bytesPerSec -ge 1KB) { '{0:N0} KB/s' -f ($bytesPerSec / 1KB) }
    else                          { '{0:N0} B/s'  -f $bytesPerSec }
}
# 字节总数 → KB / MB / GB
function Format-Bytes($bytes) {
    if ($bytes -ge 1GB)     { '{0:N2} GB' -f ($bytes / 1GB) }
    elseif ($bytes -ge 1MB) { '{0:N1} MB' -f ($bytes / 1MB) }
    else                    { '{0:N0} KB' -f ($bytes / 1KB) }
}
# 一段时间 → "2 小时 5 分" / "3 分 20 秒"
function Format-Duration($span) {
    if ($span.TotalHours -ge 1)       { '{0} 小时 {1} 分' -f [int][math]::Floor($span.TotalHours), $span.Minutes }
    elseif ($span.TotalMinutes -ge 1) { '{0} 分 {1} 秒' -f $span.Minutes, $span.Seconds }
    else                              { '{0} 秒' -f $span.Seconds }
}

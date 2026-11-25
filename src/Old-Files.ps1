function Get-OldDownloadFiles {
    param([string]$Root, [ValidateRange(0,36500)][int]$Days = 180)
    $null = Assert-CachePath $Root $Root
    $cutoff = (Get-Date).AddDays(-$Days)
    $queue = New-Object 'System.Collections.Generic.Queue[string]'
    $queue.Enqueue($Root)
    while ($queue.Count) {
        $folder = $queue.Dequeue()
        foreach ($item in @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction SilentlyContinue)) {
            try { $fresh = Assert-CachePath $item.FullName $Root } catch { continue }
            if ($fresh.PSIsContainer) { $queue.Enqueue($fresh.FullName); continue }
            if ($Days -gt 0 -and $fresh.LastWriteTime -gt $cutoff) { continue }
            [pscustomobject]@{ Selected=$false; Path=$fresh.FullName; Bytes=[long]$fresh.Length; Size=('{0:N2} G' -f ($fresh.Length / 1GB)); Modified=$fresh.LastWriteTime; Stamp=$fresh.LastWriteTimeUtc.Ticks; State='待选择' }
        }
    }
}
function Remove-ReviewedDownload {
    param([string]$Root, $Entry)
    $fresh = Assert-CachePath $Entry.Path $Root
    if ($fresh.PSIsContainer -or $fresh.Length -ne $Entry.Bytes -or $fresh.LastWriteTimeUtc.Ticks -ne $Entry.Stamp) { throw '文件已变化，请重新扫描。' }
    $handle = [IO.File]::Open($fresh.FullName, 'Open', 'Read', 'None')
    $handle.Dispose()
    Remove-Item -LiteralPath $fresh.FullName -Force -ErrorAction Stop
}

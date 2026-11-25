function Read-CleanupProgress([string]$report) {
    if (-not $report) {
        return $null 
    }
    try {
        Get-Content -LiteralPath ($report + '.progress.json') -Raw -ErrorAction Stop | ConvertFrom-Json 
    } catch {
        return $null 
    }
}
function Format-Elapsed([datetime]$start, [datetime]$now = (Get-Date)) {
    $span = $now - $start
    if ($span.TotalSeconds -lt 0) {
        return '00:00' 
    }
    return ('{0:00}:{1:00}' -f [Math]::Floor($span.TotalMinutes), $span.Seconds)
}
function Format-CleanupProgress($state, [datetime]$now = (Get-Date)) {
    if (-not $state) {
        return '正在启动清理，等待进度…' 
    }
    if ($state.Stage -eq 'Completed') {
        return '流程已结束，请查看结果' 
    }
    if ($state.Stage -eq 'Failed') {
        return '流程中断，请查看结果' 
    }
    if ($state.Stage -eq 'Duplicate') {
        return '已有清理任务运行，本次未重复启动' 
    }
    if ($state.Stage -eq 'Blocked') {
        return $state.Reason
    }
    if ($state.Stage -eq 'Unconfirmed') {
        return '系统任务尚未确认结束，请查看结果'
    }
    $count = if ($state.StepCount) {
        $state.StepCount 
    } else {
        '?' 
    }
    $label = if ($state.Mode -eq 'Deep') {
        '深度清理' 
    } else {
        '基础清理' 
    }
    $text = "$label $($state.StepIndex)/$count · $($state.StepName)`n本步已用 $(Format-Elapsed ([datetime]$state.StepStartedAt) $now)"
    if ($state.Stage -eq 'Running' -and ($now - [datetime]$state.UpdatedAt).TotalSeconds -gt 25) {
        $text += "`n进度暂未更新，请查看结果。" 
    } elseif (($now - [datetime]$state.StepStartedAt).TotalMinutes -ge 2) {
        $text += '，此步骤较耗时' 
    }
    return $text
}

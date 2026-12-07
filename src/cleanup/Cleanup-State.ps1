function Read-JobSummary([string]$report) {
    try {
        Get-Content -LiteralPath ($report + '.summary.json') -Raw -ErrorAction Stop | ConvertFrom-Json 
    } catch {
        return $null 
    }
}
function Get-CleanupOutcome($state, $summary, [string]$runId) {
    if (-not $state -or $state.RunId -ne $runId) {
        return 'Running' 
    }
    if ($state.Stage -in @('Failed', 'Duplicate', 'Blocked', 'Unconfirmed')) {
        return [string]$state.Stage 
    }
    if ($state.Stage -ne 'Completed') {
        return 'Running' 
    }
    if (-not $summary) {
        return 'Running' 
    }
    if ($summary.RunId -ne $runId -or $summary.Mode -ne $state.Mode) {
        return 'Invalid' 
    }
    if ($summary.ResultStatus -eq 'Unconfirmed' -or @($summary.Steps | Where-Object Status -eq 'Unconfirmed').Count -gt 0) { return 'Invalid' }
    $expected = if ($summary.StepCount) {
        [int]$summary.StepCount
    } else {
        [int]$summary.CompletedSteps
    }
    if ($expected -lt 1) {
        return 'Invalid'
    }
    if ($summary.Steps -and @($summary.Steps).Count -ne $expected) {
        return 'Invalid'
    }
    if ([int]$state.StepCount -ne $expected -or [int]$state.StepIndex -ne $expected -or [int]$state.CompletedSteps -ne $expected -or [int]$summary.CompletedSteps -ne $expected -or [int]$state.ActiveProcessId -ne 0 -or -not $state.Terminal) {
        return 'Invalid' 
    }
    if (-not $summary.Before -or -not $summary.After) {
        return 'Invalid' 
    }
    return 'Completed'
}

function Remove-CleanupArtifacts {
    param([Parameter(Mandatory)][string]$Report, [switch]$KeepState)
    $full = [IO.Path]::GetFullPath($Report)
    $name = [IO.Path]::GetFileName($full)
    if ($name -notmatch '^cleanup-(Basic|Deep)-\d{8}-\d{6}-[a-f0-9]{32}\.txt$') { return }
    $directory = [IO.Path]::GetDirectoryName($full)
    if (-not [IO.Directory]::Exists($directory)) { return }
    $parent = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
    while ($parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
        $parent = $parent.Parent
    }
    $suffix = if ($KeepState) { '(?:|\.(?:security|analysis|components|disk-cache)\.(?:stdout|stderr)\.txt)' }
              else { '(?:|\.(?:security|analysis|components|disk-cache)\.(?:stdout|stderr)\.txt|\.(?:progress|summary)\.json(?:\.[a-f0-9]{32}\.tmp(?:\.previous)?)?)' }
    $pattern = '^' + [regex]::Escape($name) + $suffix + '$'
    foreach ($file in @(Get-ChildItem -LiteralPath $directory -File -Force -ErrorAction Stop)) {
        if ($file.Name -match $pattern -and -not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
        }
    }
}
function Clear-StoredCleanupLogs($Paths) {
    # Never purge progress while a maintenance worker holds the shared lock.
    $mutex = $null
    $locked = $false
    try {
        $mutex = New-Object Threading.Mutex($false, 'Global\KittyCleanerMaintenanceV2')
        try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { return $false }
        foreach ($directory in @((Join-Path $Paths.Data 'logs'), (Join-Path $Paths.Root 'logs'))) {
            if (-not [IO.Directory]::Exists($directory)) { continue }
            $reports = New-Object 'System.Collections.Generic.HashSet[string]'
            foreach ($file in @(Get-ChildItem -LiteralPath $directory -File -Force -ErrorAction Stop)) {
                if ($file.Name -match '^(cleanup-(?:Basic|Deep)-\d{8}-\d{6}-[a-f0-9]{32}\.txt)(?:\..*)?$') {
                    [void]$reports.Add((Join-Path $directory $matches[1]))
                }
            }
            foreach ($report in $reports) { Remove-CleanupArtifacts $report }
        }
        return $true
    } catch { return $false }
    finally {
        if ($locked) { $mutex.ReleaseMutex() }
        if ($mutex) { $mutex.Dispose() }
    }
}

function Get-DeepCleanupReadiness($snapshot=$null) {
 $minimum=10GB
 try {
  if(-not $snapshot){$snapshot=Get-CDriveSnapshot}
  $free=[long]$snapshot.FreeBytes
  [pscustomobject]@{Allowed=($free -ge $minimum);FreeBytes=$free;MinimumBytes=$minimum;Reason=$(if($free -lt $minimum){'C 盘仅剩 '+(Format-Space $free)+'。本程序要求至少 '+(Format-Space $minimum)+' 的保守预留空间，深度清理未启动。请先释放空间。'}else{''})}
 } catch {[pscustomobject]@{Allowed=$false;FreeBytes=0;MinimumBytes=$minimum;Reason='无法读取 C 盘空间，未启动深度清理。'}}
}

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

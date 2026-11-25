function Write-JsonAtomic([string]$path, $value) {
    $path = [IO.Path]::GetFullPath($path)
    $temp = $path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $backup = $temp + '.previous'
    try {
        [IO.File]::WriteAllText($temp, ($value | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($true)))
        for ($attempt = 0; $attempt -lt 6; $attempt++) {
            try {
                if ([IO.File]::Exists($path)) {
                    [IO.File]::Replace($temp, $path, $backup) 
                } else {
                    [IO.File]::Move($temp, $path) 
                }
                return 
            } catch {
                if ($attempt -eq 5) {
                    throw 
                }
                Start-Sleep -Milliseconds 30 
            }
        }
    } finally {
        if ([IO.File]::Exists($temp)) {
            [IO.File]::Delete($temp) 
        }
        if ([IO.File]::Exists($backup)) {
            [IO.File]::Delete($backup) 
        } 
    }
}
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

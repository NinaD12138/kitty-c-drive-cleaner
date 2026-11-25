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

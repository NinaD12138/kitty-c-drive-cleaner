param([Parameter(Mandatory)][string]$UserTemp, [Parameter(Mandatory)][string]$Report, [switch]$DryRun, [string]$RunId = ([guid]::NewGuid().ToString('N')), [ValidateSet('Basic', 'Deep')][string]$Mode = 'Basic', [string]$SelectedTasks = '', [string]$CacheGroups = 'Browser,Graphics,Reports', [switch]$RemoveCacheRoots)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\Common.ps1')
foreach ($module in @('Cleanup-State', 'Cleanup-Files', 'Cleanup-Tasks')) {
    . (Join-Path $PSScriptRoot ($module + '.ps1'))
}
function Write-CleanupEvent($Context, [string]$Message) {
    $encoding = New-Object Text.UTF8Encoding($true)
    $line = '{0:HH:mm:ss}  {1}{2}' -f (Get-Date), $Message, [Environment]::NewLine
    $size = if ([IO.File]::Exists($Context.Report)) { (Get-Item -LiteralPath $Context.Report).Length } else { 3 }
    if ($size + $encoding.GetByteCount($line) -gt 64KB) { return }
    [IO.File]::AppendAllText($Context.Report, $line, $encoding)
}

function Write-CleanupHeartbeat($Context, [switch]$Force) {
    if (-not $Force -and ((Get-Date) - $Context.LastWrite).TotalSeconds -lt 1) {
        return
    }
    $Context.State.UpdatedAt = (Get-Date).ToString('o')
    Write-JsonAtomic ($Context.Report + '.progress.json') $Context.State
    $Context.LastWrite = Get-Date
}
$taskIds = if ($SelectedTasks) {@($SelectedTasks -split ',')} else {@()}
$groups = @($CacheGroups -split ',')
foreach ($group in $groups) {if ($group -notin @('Browser','Graphics','Reports')) {throw '未知缓存类目。'}}
$plan = @(Get-CleanupPlan $Mode $taskIds)
$context = @{
    RemoveCacheRoots = [bool]$RemoveCacheRoots
    CacheGroups = $groups
    UserTemp  = $UserTemp
    Report    = [IO.Path]::GetFullPath($Report)
    LastWrite = [datetime]::MinValue
    Metrics   = @{
        DeletedFiles     = 0
        DeletedBytes     = [long]0
        Skipped          = 0
        EmptyDirectories = 0
    }
    Results   = (New-Object 'System.Collections.Generic.List[object]')
    State     = [ordered]@{
        RunId           = $RunId
        Mode            = $Mode
        Stage           = 'Starting'
        StepCount       = $plan.Count
        StepIndex       = 0
        CompletedSteps  = 0
        StepName        = '准备清理'
        StartedAt       = (Get-Date).ToString('o')
        StepStartedAt   = (Get-Date).ToString('o')
        UpdatedAt       = (Get-Date).ToString('o')
        WorkerId        = $PID
        ActiveProcessId = 0
        Terminal        = $false
        Issues          = 0
        Reason          = ''
    }
}
$mutexName = if ($DryRun) {
    'Local\KittyCleanerDryRunV7'
} else {
    'Global\KittyCleanerMaintenanceV2'
}
$mutex = New-Object Threading.Mutex($false, $mutexName)
$locked = $false
try {
    try {
        $locked = $mutex.WaitOne(0)
    } catch [Threading.AbandonedMutexException] {
        $locked = $true
    }
    if (-not $locked) {
        $context.State.Stage = 'Duplicate'
        $context.State.Reason = '已有清理任务运行，本次未执行。'
        return
    }
    $context.Targets = Get-CleanupTargets $UserTemp
    $before = Get-CDriveSnapshot
    if ($Mode -eq 'Deep' -and -not $DryRun) {
        $ready = Get-DeepCleanupReadiness $before
        if (-not $ready.Allowed) {
            $context.State.Stage = 'Blocked'
            $context.State.Reason = $ready.Reason
            return
        }
    }
    foreach ($task in $plan) {
        $context.State.Stage = 'Running'
        $context.State.StepIndex++
        $context.State.StepName = $task.Name
        $context.State.StepStartedAt = (Get-Date).ToString('o')
        Write-CleanupHeartbeat $context -Force
        Write-CleanupEvent $context ($task.Name + '：开始')
        $row = [pscustomobject]@{
            Id         = $task.Id
            Name       = $task.Name
            Status     = 'Succeeded'
            Error      = ''
            StartedAt  = (Get-Date).ToString('o')
            FinishedAt = ''
        }
        try {
            if ($DryRun) {
                $row.Status = 'Simulated'
                Write-CleanupEvent $context '演练：未扫描、未删除文件，未启动系统工具。'
            } else {
                Invoke-CleanupTask $context $task.Id
            }
        } catch {
            $row.Status = if ($_.Exception.Data['ExternalRunning'] -or $context.State.ActiveProcessId -ne 0) {
                'Unconfirmed'
            } else {
                'Failed'
            }
            $row.Error = $_.Exception.Message
            $context.State.Issues++
        }
        $row.FinishedAt = (Get-Date).ToString('o')
        $context.Results.Add($row)
        $context.State.CompletedSteps++
        Write-CleanupEvent $context ($task.Name + '：' + $row.Status + ' ' + $row.Error)
        if ($row.Status -eq 'Unconfirmed') {
            break
        }
    }
    $unconfirmed = @($context.Results | Where-Object Status -eq 'Unconfirmed').Count -gt 0
    $resultStatus = if ($unconfirmed) {
        'Unconfirmed'
    } elseif ($context.State.Issues) {
        if ($Mode -eq 'Deep') {
            'Failed'
        } else {
            'Partial'
        }
    } else {
        'Succeeded'
    }
    $summary = [pscustomobject]@{
        RunId          = $RunId
        Mode           = $Mode
        Before         = $before
        After          = (Get-CDriveSnapshot)
        DryRun         = [bool]$DryRun
        FileCleanup    = [pscustomobject]$context.Metrics
        Steps          = @($context.Results.ToArray())
        StepCount      = $plan.Count
        CompletedSteps = $context.State.CompletedSteps
        Issues         = $context.State.Issues
        ErrorMessages  = @($context.Results | Where-Object Error | ForEach-Object {
                $_.Name + '：' + $_.Error
            })
        ResultStatus   = $resultStatus
    }
    Write-JsonAtomic ($context.Report + '.summary.json') $summary
    Write-CleanupEvent $context (Format-CleanupSummary $summary)
    $context.State.Stage = if ($unconfirmed) {
        'Unconfirmed'
    } else {
        'Completed'
    }
} catch {
    $context.State.Stage = 'Failed'
    $context.State.Reason = $_.Exception.Message
} finally {
    $context.State.Terminal = $true
    try {
        if ($context.State.Reason) {
            Write-CleanupEvent $context $context.State.Reason
        }
        Write-CleanupHeartbeat $context -Force
    } catch {
        Write-Error $_ -ErrorAction Continue
    }
    try { Remove-CleanupArtifacts -Report $context.Report -KeepState } catch {}
    if ($locked) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}

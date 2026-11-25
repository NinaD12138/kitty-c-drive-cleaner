. (Join-Path $base 'Job-State.ps1')
. (Join-Path $base 'Space-Guard.ps1')
$script:runId = $null
$script:runMode = 'Basic'
$script:pendingDeep = $null
$script:promptOpen = $false
$script:prompted = @{
}
function Save-CleanupDisplay($state, $summary) {
    $script:lastCleanupResult = if ($summary) { Format-CleanupSummary $summary } else { [string]$state.Reason }
    if (-not $script:lastCleanupResult) { $script:lastCleanupResult = '本次任务未完成。' }
    $script:logsNeedCleanup = $true
    if ($script:resultBox) { $script:resultBox.Text = $script:lastCleanupResult }
}
function Ask-DeepCleanup($summary) {
    if ($script:busy -or $script:promptOpen -or $script:activeReminder) {
        return 
    }
    $ready = Get-DeepCleanupReadiness
    if (-not $ready.Allowed) {
        [void][Windows.MessageBox]::Show($pet, $ready.Reason, '深度清理已暂停', 'OK', 'Warning')
        return
    }
    $intro = '是否开始深度清理？'
    if ($summary) {
        if ($summary.DryRun) {
            return 
        }
        $delta = [long]$summary.After.FreeBytes - [long]$summary.Before.FreeBytes
        $space = if ($delta -ge 0) {
            '本次净释放 ' + (Format-Space $delta) 
        } else {
            '可用空间减少 ' + (Format-Space (-$delta)) 
        }
        $intro = "基础清理流程已结束。$space。"
        if ([int]$summary.Issues -gt 0) {
            $intro += "其中 $($summary.Issues) 个步骤未完成，详见结果。" 
        }
        $intro += "`n`n下一步要继续深度清理吗？"
    }
    $question = $intro + "`n`n深度清理将分析并清理已被替代的 Windows 旧组件，可能耗时较长。旧组件清理后，部分系统回退内容会减少。个人文件不在此项范围内。需要管理员授权。"
    $script:promptOpen = $true
    try {
        $answer = [Windows.MessageBox]::Show($pet, $question, '下一步：深度清理', 'YesNo', 'Question') 
    } finally {
        $script:promptOpen = $false 
    }
    if ($answer -eq 'Yes') {
        Start-Cleanup -Mode Deep 
    }
}
function Complete-CleanupJob($state, $summary) {
    if (-not $script:busy -or (Get-CleanupOutcome $state $summary $script:runId) -ne 'Completed') {
        return 
    }
    Save-CleanupDisplay $state $summary
    $script:busy = $false
    $phase = if ($summary.Mode -eq 'Deep') {
        '深度清理' 
    } else {
        '基础清理' 
    }
    $title = if ([int]$summary.Issues -gt 0 -and $summary.Mode -eq 'Deep') {
        '深度清理未成功，请查看原因'
    } elseif ([int]$summary.Issues -gt 0) {
        "$phase 已结束，$($summary.Issues) 项未完成" 
    } else {
        "$phase 已完成" 
    }
    $delta = [long]$summary.After.FreeBytes - [long]$summary.Before.FreeBytes
    $space = if ($delta -ge 0) {
        '净释放 ' + (Format-Space $delta) 
    } else {
        '可用空间减少 ' + (Format-Space (-$delta)) 
    }
    if ($delta -lt 0 -and [int]$summary.Issues -eq 0) {
        $title = $phase + '流程已结束，可用空间未增加'
    }
    if ($summary.Mode -eq 'Basic' -and $summary.FileCleanup -and [int]$summary.FileCleanup.Skipped -gt 0) {
        $title += '；有跳过项'
    }
    $status.Text = $title + "`n" + $space
    $status.UpdateLayout()
    $pet.UpdateLayout()
    if (-not $script:activeReminder) {
        Show-Options
        Refresh-Results
    }
    if ($summary.Mode -eq 'Basic' -and -not $summary.DryRun -and -not $script:prompted.ContainsKey($script:runId)) {
        if (-not (Get-DeepCleanupReadiness).Allowed) {
            $script:pendingDeep = $null
            return
        }
        $script:prompted[$script:runId] = $true
        $script:pendingDeep = $summary
    }
}
function Update-CleanupJob {
    if (-not $script:busy) {
        return 
    }
    $state = Read-CleanupProgress $script:report
    if ($state -and $state.RunId -ne $script:runId) {
        $state = $null 
    }
    $summary = Read-JobSummary $script:report
    $outcome = Get-CleanupOutcome $state $summary $script:runId
    if ($outcome -eq 'Completed') {
        Complete-CleanupJob $state $summary
        return 
    }
    if ($outcome -in @('Failed', 'Duplicate', 'Invalid', 'Blocked', 'Unconfirmed')) {
        Save-CleanupDisplay $state $summary
        $script:busy = $false
        $script:pendingDeep = $null
        $status.Text = switch ($outcome) {
            'Unconfirmed' {
                '系统任务仍未确认结束，请查看结果'
            } 'Blocked' {
                'C 盘空间不足，深度清理未执行'
            } 'Duplicate' {
                '已有清理任务运行，本次未执行'
            } 'Invalid' {
                '结果状态不完整，请查看结果'
            } default {
                '本次流程中断，请查看结果'
            } 
        }
        Show-Options
        Refresh-Results
        return
    }
    $status.Text = Format-CleanupProgress $state
    if ($script:panel -and $script:panel.IsVisible) {
        Refresh-Results 
    }
    if ($script:process) {
        try {
            $script:process.Refresh()
            if ($script:process.HasExited -and ((-not $state -and ((Get-Date) - $script:runStartedAt).TotalSeconds -gt 5) -or ($state -and $state.WorkerId -eq $script:process.Id -and ((Get-Date) - [datetime]$state.UpdatedAt).TotalSeconds -gt 3))) {
                Save-CleanupDisplay $state $summary
                $script:busy = $false
                $script:pendingDeep = $null
                $status.Text = '任务进程已退出，未收到有效完成结果'
                Show-Options
                Refresh-Results
            }
        } catch {
            $status.ToolTip = '无法读取进程状态，继续等待本次任务的有效结果。' 
        }
    }
}
function Start-Cleanup([ValidateSet('Basic', 'Deep')][string]$Mode = 'Basic') {
    if ($script:activeReminder) {
        return
    }
    if ($script:busy -or $script:promptOpen) {
        $status.Text = '请等待当前任务或处理当前提示'
        return 
    }
    if ($Mode -eq 'Deep') {
        $ready = Get-DeepCleanupReadiness
        if (-not $ready.Allowed) {
            $status.Text = '空间不足，深度清理未执行'
            [void][Windows.MessageBox]::Show($ready.Reason, '深度清理已暂停')
            return
        }
    }
    if (-not $script:acting) {
        $script:acting = $true
        $script:animationDeadline = (Get-Date).AddSeconds(10)
        $idle.Pause()
        $idle.Visibility = 'Collapsed'
        $action.Visibility = 'Visible'
        $action.Position = [timespan]::Zero
        $action.Play()
    }
    if ($Mode -eq 'Basic' -and -not $script:armed) {
        $question = "开启单击基础清理？`n`n依次处理 C 盘用户临时文件、系统临时文件、浏览器、图形和错误报告缓存、快速安全扫描、更新下载缓存及系统存储感知。Windows 旧系统组件由后续深度清理单独处理。`n`n临时文件和更新下载缓存不设天数限制，尝试删除全部普通文件并移除空目录；占用、权限不足、系统属性与链接项跳过并记录。永久删除，不进入回收站。更新服务将临时停止并恢复，正在维护系统时跳过更新缓存。系统存储感知遵循你已有的规则。需要管理员授权。以后单击直接执行，结束后询问是否深度清理。"
        if ([Windows.MessageBox]::Show($pet, $question, '开启单击基础清理', 'YesNo', 'Warning') -ne 'Yes') {
            $status.Text = '未开启基础清理'
            return 
        }
        $script:armed = $true
        try {
            Save-Preferences 
        } catch {
            [void][Windows.MessageBox]::Show('无法保存偏好设置，下次启动会再次询问。') 
        }
    }
    try {
        $script:pendingDeep = $null
        $script:runId = [guid]::NewGuid().ToString('N')
        $script:runMode = $Mode
        $script:runStartedAt = Get-Date
        $dir = Join-Path $dataRoot 'logs'
        [void][IO.Directory]::CreateDirectory($dir)
        $script:report = Join-Path $dir ('cleanup-' + $Mode + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $script:runId + '.txt')
        $temp = Join-Path $env:LOCALAPPDATA 'Temp'
        $worker = Join-Path $base 'Cleanup-Engine.ps1'
        foreach ($value in @($worker, $temp, $script:report)) {
            if ($value.Contains('"')) {
                throw '路径含不支持的引号。' 
            } 
        }
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -UserTemp "{1}" -Report "{2}" -RunId {3} -Mode {4}' -f $worker, $temp, $script:report, $script:runId, $Mode
        $script:process = Start-Process (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $arguments -Verb RunAs -WindowStyle Hidden -PassThru
        $script:busy = $true
        $status.Text = if ($Mode -eq 'Deep') {
            '正在启动深度清理…' 
        } else {
            '正在启动基础清理…' 
        }
        Refresh-Results
    } catch {
        $script:busy = $false
        $script:pendingDeep = $null
        $status.Text = '未开始清理：授权取消或启动失败'
        [void][Windows.MessageBox]::Show($_.Exception.Message, '清理未开始') 
    }
}

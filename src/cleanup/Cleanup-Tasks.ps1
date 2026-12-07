function Get-CleanupPlan([string]$Mode, [string[]]$TaskIds) {
    if ($Mode -eq 'Deep') {
        return @([pscustomobject]@{
                Id = 'Analyze'; Name = '分析系统组件存储'
            }, [pscustomobject]@{
                Id = 'Components'; Name = '清理已替代的旧系统组件'
            })
    }
    $plan = @(
        [pscustomobject]@{
            Id = 'UserTemp'; Name = '用户临时文件'
        },
        [pscustomobject]@{
            Id = 'SystemTemp'; Name = '系统临时文件'
        },
        [pscustomobject]@{
            Id = 'Caches'; Name = '浏览器、图形与错误报告缓存'
        },
        [pscustomobject]@{
            Id = 'Security'; Name = '恶意软件快速扫描'
        },
        [pscustomobject]@{
            Id = 'Updates'; Name = '更新下载缓存'
        },
        [pscustomobject]@{
            Id = 'StorageSense'; Name = '系统存储感知'
        }
    )
    if ($TaskIds) {
        foreach ($id in $TaskIds) {if ($id -notin $plan.Id) {throw ('未知清理类目：'+$id)}}
        return @($plan | Where-Object {$_.Id -in $TaskIds})
    }
    return $plan
}
function Get-CleanupTargets([string]$UserTemp) {
    $temp = [IO.Path]::GetFullPath($UserTemp).TrimEnd('\')
    if ($temp -notmatch '^C:\\Users\\[^\\]+\\AppData\\Local\\Temp$') {
        throw '仅接受 C 盘用户 AppData\Local\Temp 路径。'
    }
    $windows = [IO.Path]::GetFullPath($env:WINDIR).TrimEnd('\')
    if (-not $windows.StartsWith('C:\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Windows 不在 C 盘，本工具未执行系统清理。'
    }
    $local = Split-Path $temp -Parent
    @{
        UserTemp   = @([pscustomobject]@{
                Root = $temp; Patterns = @('*')
            })
        SystemTemp = @([pscustomobject]@{
                Root = (Join-Path $windows 'Temp'); Patterns = @('*')
            })
        Caches     = @()
        Updates    = @([pscustomobject]@{
                Root = (Join-Path $windows 'SoftwareDistribution\Download'); Patterns = @('*')
            })
    }
}
function Get-ApplicationCacheTargets([string]$local, [string[]]$Groups = @('Browser','Graphics','Reports')) {
    $caches = New-Object 'System.Collections.Generic.List[object]'
    foreach ($suffix in @('D3DSCache', 'Microsoft\Windows\INetCache', 'Microsoft\Windows\WER\ReportArchive', 'Microsoft\Windows\WER\ReportQueue')) {
        $caches.Add([pscustomobject]@{
                Root = (Join-Path $local $suffix); Patterns = @('*')
            })
    }
    $caches.Add([pscustomobject]@{
            Root = (Join-Path $local 'Microsoft\Windows\Explorer'); Patterns = @('thumbcache_*.db')
        })
    $caches.Add([pscustomobject]@{
            Root = (Join-Path $local 'CrashDumps'); Patterns = @('*.dmp')
        })
    foreach ($browser in @('Google\Chrome\User Data', 'Microsoft\Edge\User Data')) {
        $data = Join-Path $local $browser
        if (Test-Path -LiteralPath $data -PathType Container) {
            $null = Assert-CachePath $data $data
            foreach ($profile in @(Get-ChildItem -LiteralPath $data -Directory -Force -ErrorAction Stop | Where-Object {
                        $_.Name -eq 'Default' -or $_.Name -like 'Profile *'
                    })) {
                foreach ($cache in @('Cache', 'Code Cache', 'GPUCache')) {
                    $caches.Add([pscustomobject]@{
                            Root = (Join-Path $profile.FullName $cache); Patterns = @('*')
                        })
                }
            }
        }
    }
    $firefox = Join-Path $local 'Mozilla\Firefox\Profiles'
    if (Test-Path -LiteralPath $firefox -PathType Container) {
        $null = Assert-CachePath $firefox $firefox
        foreach ($profile in @(Get-ChildItem -LiteralPath $firefox -Directory -Force -ErrorAction Stop)) {
            $caches.Add([pscustomobject]@{
                    Root = (Join-Path $profile.FullName 'cache2'); Patterns = @('*')
                })
        }
    }
    foreach ($target in $caches) {
        $group = if ($target.Root -match '\\(Google\\Chrome|Microsoft\\Edge|Mozilla\\Firefox)\\') {'Browser'}
                 elseif ($target.Root -match '\\(WER\\|CrashDumps$)') {'Reports'} else {'Graphics'}
        $drop = $group -eq 'Browser' -or $target.Root -eq (Join-Path $local 'D3DSCache')
        $target | Add-Member NoteProperty Group $group
        $target | Add-Member NoteProperty AllowRemoveRoot $drop
        if ($group -in $Groups) {$target}
    }
}
function Invoke-CacheTargets($Context, $Targets) {
    foreach ($target in $Targets) {
        try {
            $dropRoot = $Context.RemoveCacheRoots -and $target.AllowRemoveRoot
            $result = Remove-CacheContents -Root $target.Root -Patterns $target.Patterns -RemoveRoot:$dropRoot -Heartbeat {
                Write-CleanupHeartbeat $Context
            }
        } catch {
            $Context.Metrics.Skipped++
            Write-CleanupEvent $Context ('跳过缓存目录 ' + $target.Root + '：' + $_.Exception.Message)
            continue
        }
        foreach ($name in @('DeletedFiles', 'DeletedBytes', 'Skipped', 'EmptyDirectories')) {
            $Context.Metrics[$name] += $result.$name
        }
        Write-CleanupEvent $Context ('缓存 ' + $target.Root + '：删除 ' + $result.DeletedFiles + ' 个文件，逻辑大小 ' + (Format-Space $result.DeletedBytes) + '，跳过 ' + $result.Skipped + ' 项。')
        foreach ($detail in $result.Details) {
            Write-CleanupEvent $Context ('跳过 ' + $detail.Path + '：' + $detail.Reason)
        }
    }
}
function Invoke-CleanupProcess($Context, [string]$Name, [string]$Arguments, [string]$Tag, [int[]]$SuccessCodes = @(0)) {
    $exe = Join-Path $env:WINDIR ('System32\' + $Name)
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw ('系统工具不存在：' + $Name)
    }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $exe
    $info.Arguments = $Arguments
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = New-Object Diagnostics.Process
    $process.StartInfo = $info
    $output = $null
    $errors = $null
    $started = $false
    try {
        $output = [IO.File]::Open(($Context.Report + '.' + $Tag + '.stdout.txt'), [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::Read)
        $errors = [IO.File]::Open(($Context.Report + '.' + $Tag + '.stderr.txt'), [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::Read)
        $started = $process.Start()
        if (-not $started) {
            throw '系统工具未启动。'
        }
        $Context.State.ActiveProcessId = $process.Id
        # Stream both pipes concurrently to avoid deadlock and unbounded in-memory output.
        $copyOutput = $process.StandardOutput.BaseStream.CopyToAsync($output)
        $copyErrors = $process.StandardError.BaseStream.CopyToAsync($errors)
        while (-not $process.WaitForExit(1000)) {
            Write-CleanupHeartbeat $Context
        }
        $process.WaitForExit()
        $null = $copyOutput.GetAwaiter().GetResult()
        $null = $copyErrors.GetAwaiter().GetResult()
        $code = $process.ExitCode
        if ($code -notin $SuccessCodes) {
            throw ($Name + ' 退出码 ' + $code + '。')
        }
        return $code
    } finally {
        if ($started -and $process.HasExited) {
            $Context.State.ActiveProcessId = 0
        }
        if ($output) {
            $output.Dispose()
        }
        if ($errors) {
            $errors.Dispose()
        }
        $process.Dispose()
    }
}
function Invoke-UpdateDownloadCleanup($Context) {
    if (Get-Process TiWorker, TrustedInstaller, MoUsoCoreWorker -ErrorAction SilentlyContinue) {
        throw '更新维护进程仍在运行，未清理更新缓存。'
    }
    $restore = New-Object 'System.Collections.Generic.List[string]'
    $errors = New-Object 'System.Collections.Generic.List[string]'
    try {
        foreach ($name in @('BITS', 'wuauserv')) {
            $service = Get-Service -Name $name -ErrorAction Stop
            if ($service.Status -eq 'Running') {
                $restore.Add($name)
                Stop-Service -Name $name -ErrorAction Stop
                $service.WaitForStatus('Stopped', [timespan]::FromSeconds(30))
            } elseif ($service.Status -ne 'Stopped') {
                throw ($name + ' 正在切换状态，未清理更新缓存。')
            }
        }
        if (@(Get-Service BITS, wuauserv | Where-Object Status -ne 'Stopped').Count -or (Get-Process TiWorker, TrustedInstaller, MoUsoCoreWorker -ErrorAction SilentlyContinue)) {
            throw '更新服务恢复运行，未清理更新缓存。'
        }
        Invoke-CacheTargets $Context $Context.Targets.Updates
    } catch {
        $errors.Add($_.Exception.Message)
    } finally {
        foreach ($name in $restore) {
            try {
                Start-Service -Name $name -ErrorAction Stop
                $service = Get-Service -Name $name
                $service.WaitForStatus('Running', [timespan]::FromSeconds(30))
            } catch {
                $errors.Add('恢复 ' + $name + ' 失败：' + $_.Exception.Message)
            }
        }
    }
    if ($errors.Count) {
        throw ($errors -join '；')
    }
}
function Invoke-CleanupStorageSense($Context, [int]$TimeoutSeconds = 600) {
    $task = Get-ScheduledTask -TaskPath '\Microsoft\Windows\DiskFootprint\' -TaskName StorageSense -ErrorAction Stop
    if ($task.State -eq 'Disabled') {
        throw '存储感知已禁用，未运行。'
    }
    if ($task.State -eq 'Running') {
        $error = New-Object InvalidOperationException('存储感知已在运行，未重复启动；无法确认完成。')
        $error.Data['ExternalRunning'] = $true
        throw $error
    }
    $previous = (Get-ScheduledTaskInfo -InputObject $task).LastRunTime
    Start-ScheduledTask -InputObject $task
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $observed = $false
    do {
        Start-Sleep -Seconds 1
        Write-CleanupHeartbeat $Context
        $current = Get-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName
        $info = Get-ScheduledTaskInfo -InputObject $current
        if ($info.LastRunTime -gt $previous) {
            $observed = $true
        }
        if ($observed -and $current.State -ne 'Running') {
            if ($info.LastTaskResult -ne 0) {
                throw ('存储感知结果码 ' + $info.LastTaskResult)
            }
            return
        }
    }while ((Get-Date) -lt $deadline)
    $error = New-Object InvalidOperationException('等待存储感知超时，未确认任务完成；请查看系统存储设置。')
    $error.Data['ExternalRunning'] = $true
    throw $error
}
function Invoke-CleanupTask($Context, [string]$Id) {
    switch ($Id) {
        'UserTemp' {
            Invoke-CacheTargets $Context $Context.Targets.UserTemp
        }
        'SystemTemp' {
            Invoke-CacheTargets $Context $Context.Targets.SystemTemp
        }
        'Caches' {
            $groups = if ($Context.CacheGroups) {$Context.CacheGroups} else {@('Browser','Graphics','Reports')}
            Invoke-CacheTargets $Context @(Get-ApplicationCacheTargets (Split-Path $Context.UserTemp -Parent) $groups)
        }
        'Updates' {
            Invoke-UpdateDownloadCleanup $Context
        }
        'Security' {
            $null = Invoke-CleanupProcess $Context 'MRT.exe' '/Q' 'security'
            Write-CleanupEvent $Context 'MRT 快速扫描已退出；扫描结果见 Windows\debug\mrt.log。'
        }
        'StorageSense' {
            Invoke-CleanupStorageSense $Context
        }
        'Analyze' {
            $null = Invoke-CleanupProcess $Context 'Dism.exe' '/Online /Cleanup-Image /AnalyzeComponentStore' 'analysis' @(0, 3010)
        }
        'Components' {
            if ($Context.Results[0].Status -ne 'Succeeded') {
                throw '组件分析没有成功，未启动清理。'
            }
            $ready = Get-DeepCleanupReadiness
            if (-not $ready.Allowed) {
                throw $ready.Reason
            }
            $code = Invoke-CleanupProcess $Context 'Dism.exe' '/Online /Cleanup-Image /StartComponentCleanup' 'components' @(0, 3010)
            if ($code -eq 3010) {
                Write-CleanupEvent $Context 'Windows 提示需要重启。'
            }
        }
        default {
            throw ('未知任务：' + $Id)
        }
    }
}

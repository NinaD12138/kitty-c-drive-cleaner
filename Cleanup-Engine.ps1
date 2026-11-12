param([string]$UserTemp,[string]$Report,[switch]$DryRun,[string]$RunId=([guid]::NewGuid().ToString('N')),[ValidateSet('Basic','Deep')][string]$Mode='Basic')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Storage.ps1')
. (Join-Path $PSScriptRoot 'Job-State.ps1')
. (Join-Path $PSScriptRoot 'Cleanup-Files.ps1')
. (Join-Path $PSScriptRoot 'Cleanup-System.ps1')
$script:cleanupMetrics=@{DeletedFiles=0;DeletedBytes=[long]0;Skipped=0;EmptyDirectories=0}
. (Join-Path $PSScriptRoot 'Space-Guard.ps1')
$snapshotBefore=$null; $script:issues=0; $script:stepIndex=0; $script:completedSteps=0
$script:rows=New-Object 'System.Collections.Generic.List[string]'
$script:stepErrors=New-Object 'System.Collections.Generic.List[string]'
$script:progress=[ordered]@{RunId=$RunId;Mode=$Mode;Stage='Starting';StepCount=$(if($Mode -eq 'Deep') {2}else{6});StepIndex=0;CompletedSteps=0;StepName='准备清理';StartedAt=(Get-Date).ToString('o');StepStartedAt=(Get-Date).ToString('o');UpdatedAt=(Get-Date).ToString('o');WorkerId=$PID;ActiveProcessId=0;Terminal=$false;Issues=0}
function Write-ProgressState {
 $script:progress.UpdatedAt=(Get-Date).ToString('o')
 Write-JsonAtomic ($Report+'.progress.json') $script:progress
}
function Record($text) {
 $script:rows.Add(('{0:HH:mm:ss}  {1}' -f (Get-Date),$text))
 [IO.File]::WriteAllLines($Report,$script:rows,(New-Object Text.UTF8Encoding($true)))
}
function Step($name,[scriptblock]$action) {
 $script:stepIndex++; $script:progress.Stage='Running'; $script:progress.StepIndex=$script:stepIndex; $script:progress.StepName=$name; $script:progress.StepStartedAt=(Get-Date).ToString('o')
 Write-ProgressState; Record "$name · 开始"
 $ok=$true
 try {
  if($DryRun) { Record "$name · 演练，不执行实际操作" }
  else { $result=& $action; Record ($name+' · '+($result -join ' ')) }
 } catch { $ok=$false; $script:issues++;$script:stepErrors.Add($name+'：'+$_.Exception.Message); Record "$name · 未完成：$($_.Exception.Message)" }
 finally { $script:completedSteps++; $script:progress.CompletedSteps=$script:completedSteps; $script:progress.Issues=$script:issues; Write-ProgressState }
 return $ok
}
function Run-SystemTool([string]$exe,[string]$arguments,[string]$tag) {
 if(-not (Test-Path -LiteralPath $exe)) { throw '系统工具未安装。' }
 $outPath=$Report+'.'+$tag+'.stdout.txt'; $errPath=$Report+'.'+$tag+'.stderr.txt'
 $info=New-Object Diagnostics.ProcessStartInfo
 $info.FileName=$exe; $info.Arguments=$arguments; $info.UseShellExecute=$false; $info.CreateNoWindow=$true; $info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
 $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
 $p=New-Object Diagnostics.Process; $p.StartInfo=$info
 if(-not $p.Start()) { throw '系统工具未能启动。' }
 $stdout=$p.StandardOutput.ReadToEndAsync(); $stderr=$p.StandardError.ReadToEndAsync()
 $script:progress.ActiveProcessId=$p.Id; Write-ProgressState
 try {
  while(-not $p.WaitForExit(1500)) { Write-ProgressState }
  $p.WaitForExit()
  while(-not $stdout.IsCompleted -or -not $stderr.IsCompleted) { Start-Sleep -Milliseconds 200; Write-ProgressState }
  [IO.File]::WriteAllText($outPath,$stdout.GetAwaiter().GetResult(),(New-Object Text.UTF8Encoding($true)))
  [IO.File]::WriteAllText($errPath,$stderr.GetAwaiter().GetResult(),(New-Object Text.UTF8Encoding($true)))
  $code=$p.ExitCode
  if($code -notin @(0,3010)) {$description=(New-Object ComponentModel.Win32Exception($code)).Message;throw "系统工具退出码 $code（$description），详情请查看同目录诊断记录。" }
  return $code
 } finally {
  if($p.HasExited) { $script:progress.ActiveProcessId=0; Write-ProgressState }
  $p.Dispose()
 }
}
function Get-UserTempScope {
 $full=[IO.Path]::GetFullPath($UserTemp).TrimEnd('\')
 if($full -notmatch '^C:\\Users\\[^\\]+\\AppData\\Local\\Temp$') { throw '当前用户临时目录不符合 C 盘限定范围。' }
 return $full
}
$mutexName=if($DryRun) {'Local\KittyCleanerDryRunV5'}else{'Global\KittyCleanerMaintenanceV2'}
$mutex=New-Object Threading.Mutex($false,$mutexName); $locked=$false
try {
 try { $locked=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked=$true }
 if(-not $locked) { $script:progress.Stage='Duplicate'; $script:progress.Terminal=$true; Record '已有清理任务运行，本次未执行。'; Write-ProgressState; return }
 $snapshotBefore=Get-CDriveSnapshot; Write-ProgressState
 Record ('清理前 C 盘可用：'+(Format-Space $snapshotBefore.FreeBytes))
 if($Mode -eq 'Deep' -and -not $DryRun){$ready=Get-DeepCleanupReadiness $snapshotBefore;if(-not $ready.Allowed){$script:progress.Stage='Blocked';$script:progress.Terminal=$true;$script:progress['Reason']=$ready.Reason;Record $ready.Reason;Write-ProgressState;return}}
 if($Mode -eq 'Basic') {
  [void](Step '用户临时文件（不限时间）' { Remove-CacheFiles (Get-UserTempScope) })
  [void](Step '系统临时文件（不限时间）' { Remove-CacheFiles (Join-Path $env:WINDIR 'Temp') })
  [void](Step 'Windows 磁盘缓存清理' { Invoke-CacheDiskCleanup })
  [void](Step '恶意软件快速扫描' {
   $code=Run-SystemTool (Join-Path $env:WINDIR 'System32\MRT.exe') '/Q' 'security'
   "扫描结束，退出码 $code；安全扫描详情见 Windows\debug\mrt.log。"
  })
  [void](Step '更新下载缓存（不限时间）' { Invoke-UpdateCacheCleanup })
  [void](Step '存储感知' {
   $task=Get-ScheduledTask -TaskPath '\Microsoft\Windows\DiskFootprint\' -TaskName 'StorageSense' -ErrorAction Stop
   if($task.State -in @('Disabled','Running')) { throw '存储感知任务已禁用或正在运行，本次跳过。' }
   $before=(Get-ScheduledTaskInfo -InputObject $task).LastRunTime
   Start-ScheduledTask -InputObject $task; $deadline=(Get-Date).AddMinutes(10); $observed=$false
   do {
    Start-Sleep -Seconds 2; Write-ProgressState
    $current=Get-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName
    $info=Get-ScheduledTaskInfo -InputObject $current
    if($info.LastRunTime -gt $before) { $observed=$true }
    if($observed -and $current.State -ne 'Running') {
     if($info.LastTaskResult -ne 0) { throw "任务结果码 $($info.LastTaskResult)" }
     return '存储感知已结束，按系统原有规则处理。'
    }
   } while((Get-Date) -lt $deadline)
   throw '等待存储感知结束超时，无法确认完成。'
  })
 } else {
  if(-not ([IO.Path]::GetFullPath($env:WINDIR)).StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Windows 不在 C 盘，本次未执行系统组件清理。' }
  $analysis=Step '分析系统组件存储' {
   [void](Run-SystemTool (Join-Path $env:WINDIR 'System32\Dism.exe') '/Online /Cleanup-Image /AnalyzeComponentStore' 'analysis')
   '组件存储分析已结束。'
  }
  [void](Step '清理已被替代的旧系统组件' {
   if(-not $analysis) { throw '前面的分析未完成，未执行组件清理。' }
   $ready=Get-DeepCleanupReadiness;if(-not $ready.Allowed){throw $ready.Reason}
   $code=Run-SystemTool (Join-Path $env:WINDIR 'System32\Dism.exe') '/Online /Cleanup-Image /StartComponentCleanup' 'components'
   if($code -eq 3010) { '组件清理已结束，Windows 提示需要重启。' } else { '旧系统组件清理已结束。' }
  })
 }
 if($script:completedSteps -ne $script:progress.StepCount -or $script:progress.ActiveProcessId -ne 0) { throw '仍有步骤或系统进程未结束，不能发布完成结果。' }
 Record '本次流程已结束；未完成或跳过的步骤详见记录。'
 $summary=[pscustomobject]@{RunId=$RunId;Mode=$Mode;Before=$snapshotBefore;After=(Get-CDriveSnapshot);DryRun=[bool]$DryRun;FileCleanup=[pscustomobject]$script:cleanupMetrics;CompletedSteps=$script:completedSteps;Issues=$script:issues;ErrorMessages=@($script:stepErrors.ToArray());ResultStatus=$(if($script:issues -gt 0 -and $Mode -eq 'Deep'){'Failed'}elseif($script:issues -gt 0){'Partial'}else{'Succeeded'})}
 Write-JsonAtomic ($Report+'.summary.json') $summary
 Record (Format-CleanupSummary $summary)
 $script:progress.Stage='Completed'; $script:progress.Terminal=$true; Write-ProgressState
} catch {
 $script:progress.Stage='Failed'; $script:progress.Terminal=$true
 try { Record ('流程中断：'+$_.Exception.Message); Write-ProgressState } catch {}
} finally { if($locked) { $mutex.ReleaseMutex() }; $mutex.Dispose() }

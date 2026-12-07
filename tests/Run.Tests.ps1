$ErrorActionPreference='Stop'
$sourceRoot=Join-Path (Split-Path $PSScriptRoot -Parent) 'src'
. (Join-Path $sourceRoot 'Common.ps1')
$base = Join-Path $sourceRoot 'cleanup'
foreach($module in @('Cleanup-State','Cleanup-Files','Cleanup-Tasks')){. (Join-Path $base ($module+'.ps1'))}
function Assert($condition,[string]$message){if(-not $condition){throw $message}}
$scratch=Join-Path $PSScriptRoot ('.scratch-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($scratch)
try{
 $paths=Get-AppPaths
 Assert ($paths.Source -eq $sourceRoot -and $paths.Root -eq (Split-Path $sourceRoot -Parent)) 'Application layout root incorrect'
 Assert ($paths.Assets -eq (Join-Path $paths.Root 'assets') -and $paths.Data -eq (Join-Path $paths.Root 'data')) 'Assets/data paths incorrect'
 $legacy=Join-Path $scratch 'legacy';[void][IO.Directory]::CreateDirectory($legacy)
 [IO.File]::WriteAllText((Join-Path $legacy 'preferences.json'),'{"automaticCleanup":true}')
 $testPaths=[pscustomobject]@{Root=$legacy;Data=(Join-Path $legacy 'data')}
 Initialize-AppData $testPaths
 [IO.File]::WriteAllText((Join-Path $legacy 'preferences.json'),'{"automaticCleanup":false}')
 Initialize-AppData $testPaths
 Assert ((Get-Content (Join-Path $testPaths.Data 'preferences.json') -Raw | ConvertFrom-Json).automaticCleanup) 'Legacy import overwrote existing settings'
 'PASS: source/assets/data layout and non-overwriting legacy settings import.'
 $cache=Join-Path $scratch 'cache';[void][IO.Directory]::CreateDirectory((Join-Path $cache 'nested\empty'))
 foreach($name in @('new.tmp','readonly.tmp','locked.tmp','system.tmp','nested\old.tmp')){[IO.File]::WriteAllText((Join-Path $cache $name),'12345')}
 [IO.File]::SetAttributes((Join-Path $cache 'readonly.tmp'),[IO.FileAttributes]::ReadOnly)
 [IO.File]::SetAttributes((Join-Path $cache 'system.tmp'),[IO.FileAttributes]::System)
 $preview=Remove-CacheContents $cache -DryRun
 Assert ($preview.CandidateFiles -eq 4 -and $preview.DeletedFiles -eq 0 -and (Test-Path (Join-Path $cache 'new.tmp'))) 'Preview deleted files or miscounted candidates'
 $lock=[IO.File]::Open((Join-Path $cache 'locked.tmp'),'Open','ReadWrite','None')
 try{$result=Remove-CacheContents $cache}finally{$lock.Dispose()}
 Assert ($result.DeletedFiles -eq 3 -and $result.DeletedBytes -eq 15 -and $result.Skipped -eq 2) 'Deletion counts or lock/system handling incorrect'
 Assert ((Test-Path $cache) -and -not (Test-Path (Join-Path $cache 'nested'))) 'Root/empty-directory handling incorrect'
 $patternRoot=Join-Path $scratch 'patterns';[void][IO.Directory]::CreateDirectory($patternRoot)
 foreach($name in @('thumbcache_test.db','Bookmarks')){[IO.File]::WriteAllText((Join-Path $patternRoot $name),'data')}
 $filtered=Remove-CacheContents $patternRoot -Patterns @('thumbcache_*.db')
 Assert ($filtered.DeletedFiles -eq 1 -and (Test-Path (Join-Path $patternRoot 'Bookmarks'))) 'Pattern boundary failed'
 $outside=Join-Path $scratch 'outside';[void][IO.Directory]::CreateDirectory($outside);[IO.File]::WriteAllText((Join-Path $outside 'keep.txt'),'keep')
 $junction=Join-Path $cache 'junction';$junctionCreated=$false
 try{New-Item -ItemType Junction -Path $junction -Target $outside | Out-Null;$junctionCreated=$true}catch{if($_.Exception.Message -notmatch 'Access is denied|拒绝访问'){throw};'SKIP: junction creation is prohibited by the host sandbox.'}
 if($junctionCreated){try{$null=Remove-CacheContents $cache;Assert (Test-Path (Join-Path $outside 'keep.txt')) 'Junction traversal deleted outside data'}finally{[IO.Directory]::Delete($junction,$false)}}
 $rejected=$false;try{$null=Assert-CachePath $outside $cache}catch{$rejected=$true};Assert $rejected 'Sibling path accepted'
 $rejected=$false;try{$null=Get-CleanupTargets 'C:\Users\Lenovo\Downloads'}catch{$rejected=$true};Assert $rejected 'Personal directory accepted as temp'
 'PASS: preview, recent/readonly/locked/system files, empty directories, filters and path boundaries (junction test when permitted).'

 $context=@{Metrics=@{DeletedFiles=0;DeletedBytes=[long]0;Skipped=0;EmptyDirectories=0};Targets=@{Updates=@()};Report=(Join-Path $scratch 'native.txt');State=@{ActiveProcessId=0}}
 $script:services=@{BITS=$true;wuauserv=$true};$script:events=New-Object 'System.Collections.Generic.List[string]'
 $originalCacheTargets=(Get-Item Function:Invoke-CacheTargets).ScriptBlock
 function Get-Process { [CmdletBinding()]param([string[]]$Name) }
 function Get-Service { [CmdletBinding()]param([string[]]$Name) foreach($n in $Name){$item=[pscustomobject]@{Name=$n;Status=$(if($script:services[$n]){'Running'}else{'Stopped'})};$item | Add-Member ScriptMethod WaitForStatus {param($status,$timeout)} -PassThru} }
 function Stop-Service { [CmdletBinding()]param($Name) $script:events.Add('stop:'+$Name);$script:services[$Name]=$false }
 function Start-Service { [CmdletBinding()]param($Name) $script:events.Add('start:'+$Name);$script:services[$Name]=$true }
 function Invoke-CacheTargets {throw 'simulated deletion failure'}
 $failed=$false;try{Invoke-UpdateDownloadCleanup $context}catch{$failed=$true}
 Assert ($failed -and $script:services.BITS -and $script:services.wuauserv -and $script:events.Count -eq 4) 'Services not restored after failure'
 foreach($name in @('Get-Process','Get-Service','Stop-Service','Start-Service')){Remove-Item ('Function:'+ $name)}
 Set-Item Function:Invoke-CacheTargets $originalCacheTargets
 function Get-ScheduledTask { [CmdletBinding()]param($TaskPath,$TaskName) [pscustomobject]@{State='Running';TaskPath=$TaskPath;TaskName=$TaskName} }
 $unconfirmed=$false;try{Invoke-CleanupStorageSense $context}catch{$unconfirmed=[bool]$_.Exception.Data['ExternalRunning']}
 Assert $unconfirmed 'Running Storage Sense reported completion'
 Remove-Item Function:Get-ScheduledTask
 function Write-CleanupHeartbeat($Context){}
 $code=Invoke-CleanupProcess $context 'WindowsPowerShell\v1.0\powershell.exe' '-NoProfile -Command exit 0' 'success'
 Assert ($code -eq 0 -and $context.State.ActiveProcessId -eq 0) 'Native exit/active-process tracking failed'
 $failed=$false;try{$null=Invoke-CleanupProcess $context 'WindowsPowerShell\v1.0\powershell.exe' '-NoProfile -Command exit 5' 'failure'}catch{$failed=$true}
 Assert ($failed -and $context.State.ActiveProcessId -eq 0) 'Failed native exit swallowed'
 $context.Results=@([pscustomobject]@{Status='Failed'})
 $failed=$false;try{Invoke-CleanupTask $context Components}catch{$failed=$_.Exception.Message -match '分析'}
 Assert $failed 'DISM cleanup allowed after failed analysis'
 'PASS: mocked service restoration and pending Storage Sense; harmless child-process exit codes; analysis gate.'

 $snapshot=[pscustomobject]@{TotalBytes=100GB;FreeBytes=5GB;Time=(Get-Date).ToString('o')}
 $state=[pscustomobject]@{RunId='test';Mode='Basic';Stage='Completed';StepCount=4;StepIndex=4;CompletedSteps=4;ActiveProcessId=0;Terminal=$true}
 $summary=[pscustomobject]@{RunId='test';Mode='Basic';StepCount=4;CompletedSteps=4;Before=$snapshot;After=$snapshot}
 Assert ((Get-CleanupOutcome $state $summary 'test') -eq 'Completed') 'Protocol still hardcodes six steps'
 $state.ActiveProcessId=123;Assert ((Get-CleanupOutcome $state $summary 'test') -eq 'Invalid') 'Active process accepted as complete'
 $state.ActiveProcessId=0;$state.Stage='Unconfirmed';Assert ((Get-CleanupOutcome $state $summary 'test') -eq 'Unconfirmed') 'Unconfirmed state lost'
 Assert (-not (Get-DeepCleanupReadiness $snapshot).Allowed) 'Low-space component guard missing'
 $jsonPath=Join-Path $scratch 'atomic.json';Write-JsonAtomic $jsonPath @{Count=1};Write-JsonAtomic $jsonPath @{Count=2}
 Assert (((Get-Content $jsonPath -Raw | ConvertFrom-Json).Count) -eq 2) 'Atomic JSON replace failed'
 'PASS: dynamic step count, active-process/terminal state, low-space guard, atomic state replacement.'

 # Temporary details are removed before state is consumed; unrelated files remain.
 $logRoot=Join-Path $scratch 'log-lifetime';[void][IO.Directory]::CreateDirectory($logRoot)
 $report=Join-Path $logRoot ('cleanup-Basic-20261125-161631-'+[guid]::NewGuid().ToString('N')+'.txt')
 foreach($suffix in @('', '.security.stdout.txt', '.security.stderr.txt', '.summary.json', '.progress.json', '.notes.txt')){[IO.File]::WriteAllText(($report+$suffix),'test')}
 Remove-CleanupArtifacts $report -KeepState
 Assert (-not(Test-Path $report) -and -not(Test-Path ($report+'.security.stdout.txt'))) 'Detailed log/output files retained'
 Assert ((Test-Path ($report+'.summary.json')) -and (Test-Path ($report+'.progress.json'))) 'IPC state deleted before result consumption'
 Remove-CleanupArtifacts $report
 Assert (-not(Test-Path ($report+'.summary.json')) -and -not(Test-Path ($report+'.progress.json'))) 'Consumed state files retained'
 Assert (Test-Path ($report+'.notes.txt')) 'Unrelated file deleted'
 $tokens=$null;$parseErrors=$null
 $engineAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $base 'Cleanup-Engine.ps1'),[ref]$tokens,[ref]$parseErrors)
 $writer=$engineAst.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Write-CleanupEvent'},$true)
 . ([scriptblock]::Create($writer.Extent.Text))
 $logContext=@{Report=$report}
 for($i=0;$i -lt 100;$i++){Write-CleanupEvent $logContext ('x'*2000)}
 Assert ((Get-Item $report).Length -le 64KB) 'Detailed log exceeds size limit'
 Remove-CleanupArtifacts $report
 'PASS: ephemeral details, result-consumption ordering, unrelated-file preservation and 64 K limit.'

 # Replace operations only in a disposable engine COPY, not in production code.
 $engine=[IO.File]::ReadAllText((Join-Path $base 'Cleanup-Engine.ps1')).Replace('Global\KittyCleanerMaintenanceV2',('Local\KittyCleanerTest-'+[guid]::NewGuid().ToString('N'))).Replace('$PSScriptRoot',("'"+$base.Replace("'","''")+"'"))
 foreach($scenario in @('Success','Failure','Pending','DryRun')){
  $stub=@'
function Get-CleanupTargets {param($UserTemp) @{} }
function Get-CDriveSnapshot { [pscustomobject]@{TotalBytes=100GB;FreeBytes=20GB;Time=(Get-Date).ToString('o')} }
function Invoke-CleanupTask($Context,$Id){
 if('SCENARIO' -eq 'Failure' -and $Id -eq 'Security'){throw 'simulated task failure'}
 if('SCENARIO' -eq 'Pending' -and $Id -eq 'StorageSense'){$e=New-Object InvalidOperationException('pending');$e.Data['ExternalRunning']=$true;throw $e}
 if('SCENARIO' -eq 'DryRun'){throw 'Dry run invoked a real operation'}
}
'@
  $copy=$engine.Replace('function Write-CleanupEvent',($stub.Replace('SCENARIO',$scenario)+"`r`nfunction Write-CleanupEvent"))
  $enginePath=Join-Path $scratch ('engine-'+$scenario+'.ps1');[IO.File]::WriteAllText($enginePath,$copy,(New-Object Text.UTF8Encoding($true)))
  $report=Join-Path $scratch ('cleanup-Basic-20261125-161631-'+[guid]::NewGuid().ToString('N')+'.txt')
  $arguments=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$enginePath,'-UserTemp','C:\Users\Test\AppData\Local\Temp','-Report',$report,'-RunId',$scenario)
  if($scenario -eq 'DryRun'){$arguments+='-DryRun'}
  & (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') @arguments
  Assert ($LASTEXITCODE -eq 0) ('Engine failed: '+$scenario)
  Assert (-not(Test-Path $report)) ('Detailed engine log retained: '+$scenario)
  $progress=Get-Content ($report+'.progress.json') -Raw | ConvertFrom-Json
  $result=Read-JobSummary $report
  Assert ($result -and $result.Steps.Count -eq 6 -and $result.CompletedSteps -eq 6) ('Engine results incomplete: '+$scenario)
  $expected=if($scenario -eq 'Pending'){'Unconfirmed'}else{'Completed'}
  Assert ((Get-CleanupOutcome $progress $result $scenario) -eq $expected) ('Wrong terminal state: '+$scenario)
  if($scenario -eq 'Failure'){Assert ($result.Issues -eq 1 -and $result.ResultStatus -eq 'Partial') 'Failure swallowed'}
  if($scenario -eq 'DryRun'){Assert ($result.DryRun -and @($result.Steps | Where-Object Status -ne Simulated).Count -eq 0) 'Dry run did actual work'}
 }
 'PASS: engine success, partial failure, pending system task and dry-run scenarios.'
 'ALL TESTS PASSED. No system cache deleted; no real maintenance or service changes performed.'
}finally{
 $resolved=[IO.Path]::GetFullPath($scratch)
 $expectedParent=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')+'\'
 if($resolved.StartsWith($expectedParent,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved).StartsWith('.scratch-')){Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue}
}

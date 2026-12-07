$ErrorActionPreference='Stop'
$base=Join-Path (Split-Path $PSScriptRoot -Parent) 'src\cleanup'
. (Join-Path $base 'Cleanup-Files.ps1')
. (Join-Path $base 'Cleanup-Tasks.ps1')
$fixture=Join-Path $PSScriptRoot ('.scratch-category-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
 $cache=Join-Path $fixture 'cache';[void][IO.Directory]::CreateDirectory($cache)
 [IO.File]::WriteAllText((Join-Path $cache 'file.tmp'),'test')
 $r=Remove-CacheContents $cache -RemoveRoot -DryRun
 if(-not (Test-Path -LiteralPath $cache) -or $r.DeletedFiles -ne 0){throw 'Dry run removed root'}
 $r=Remove-CacheContents $cache -RemoveRoot
 if(Test-Path -LiteralPath $cache){throw 'Selected empty cache root remains'}
 [void][IO.Directory]::CreateDirectory($cache)
 $locked=Join-Path $cache 'locked';[IO.File]::WriteAllText($locked,'test')
 $handle=[IO.File]::Open($locked,'Open','ReadWrite','None')
 try{$r=Remove-CacheContents $cache -RemoveRoot}finally{$handle.Dispose()}
 if(-not (Test-Path -LiteralPath $cache) -or $r.Skipped -ne 1){throw 'Locked root was not preserved'}
 $r=Remove-CacheContents $cache
 if(-not (Test-Path -LiteralPath $cache)){throw 'Default removed root'}
 $plan=@(Get-CleanupPlan Basic @('Caches','UserTemp'))
 if(($plan.Id -join ',') -ne 'UserTemp,Caches'){throw 'Task selection ignored'}
 $failed=$false;try{Get-CleanupPlan Basic @('Unknown')}catch{$failed=$true}
 if(-not $failed){throw 'Invalid task accepted'}
 $local=Join-Path $fixture 'local'
 [void][IO.Directory]::CreateDirectory((Join-Path $local 'Google\Chrome\User Data\Default\Cache'))
 $browser=@(Get-ApplicationCacheTargets $local @('Browser'))
 if($browser.Count -ne 3 -or @($browser|Where-Object {-not $_.AllowRemoveRoot}).Count){throw 'Browser cache group failed'}
 $graphics=@(Get-ApplicationCacheTargets $local @('Graphics'))
 if(@($graphics|Where-Object {$_.AllowRemoveRoot -and $_.Root -ne (Join-Path $local 'D3DSCache')}).Count){throw 'System directory root removal enabled'}
 if(@(Get-ApplicationCacheTargets $local @('Reports')|Where-Object AllowRemoveRoot).Count){throw 'Report root removal enabled'}
 $report=Join-Path $fixture 'engine.txt'
 & (Join-Path $base 'Cleanup-Engine.ps1') -UserTemp 'C:\Users\Test\AppData\Local\Temp' -Report $report -DryRun -SelectedTasks 'UserTemp,Caches' -CacheGroups Browser -RemoveCacheRoots
 $summary=Get-Content -LiteralPath ($report+'.summary.json') -Raw | ConvertFrom-Json
 if($summary.StepCount -ne 2 -or ($summary.Steps.Id -join ',') -ne 'UserTemp,Caches'){throw 'Engine ignored selected tasks'}
 'PASS: category filtering; selected root deletion; default, dry-run and occupied root preservation; application-only root policy; selected engine steps in dry run.'
}finally{
 $absolute=[IO.Path]::GetFullPath($fixture)
 $prefix=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')+'\.scratch-category-'
 if(-not $absolute.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid fixture cleanup path'}
 Remove-Item -LiteralPath $absolute -Recurse -Force
}

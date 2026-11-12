function Get-DeepCleanupReadiness($snapshot=$null) {
 $minimum=10GB
 try {
  if(-not $snapshot){$snapshot=Get-CDriveSnapshot}
  $free=[long]$snapshot.FreeBytes
  [pscustomobject]@{Allowed=($free -ge $minimum);FreeBytes=$free;MinimumBytes=$minimum;Reason=$(if($free -lt $minimum){'C 盘仅剩 '+(Format-Space $free)+'。本程序要求至少 '+(Format-Space $minimum)+' 的保守预留空间，深度清理未启动。请先释放空间。'}else{''})}
 } catch {[pscustomobject]@{Allowed=$false;FreeBytes=0;MinimumBytes=$minimum;Reason='无法读取 C 盘空间，未启动深度清理。'}}
}
function Get-CleanupFailureMessages($summary,[string]$report) {
 if($summary.ErrorMessages){return @($summary.ErrorMessages)}
 if([int]$summary.Issues -le 0 -or -not $report){return @()}
 try {@(Get-Content -LiteralPath $report -Tail 60 -ErrorAction Stop | Where-Object {$_ -match '未完成[:：]|流程中断[:：]|流程异常[:：]'} | Select-Object -Last 5)} catch {@()}
}

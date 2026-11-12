function Invoke-CacheDiskCleanup {
 if(-not ('KittyCleanup.DiskCache' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'DiskCache.cs') -ErrorAction Stop}
 $failures=New-Object 'System.Collections.Generic.List[string]'
 foreach($category in [KittyCleanup.DiskCache]::Allowed){
  Write-ProgressState
  try{[KittyCleanup.DiskCache]::Clean($category);Record ('磁盘缓存处理结束：'+$category)}
  catch{$failures.Add($category+'：'+$_.Exception.Message);Record ('磁盘缓存未完成：'+$category+'：'+$_.Exception.Message)}
 }
 if($failures.Count){throw ($failures -join '；')}
 '已通过 Windows 磁盘清理接口处理 C 盘图形、缩略图、浏览器、传递优化与错误报告缓存；系统处理器不提供逐文件删除数量。'
}
function Invoke-UpdateCacheCleanup {
 if(Get-Process TiWorker,TrustedInstaller,MoUsoCoreWorker -ErrorAction SilentlyContinue){throw '检测到更新维护进程，未中断更新；下载缓存未清理。'}
 $restore=New-Object 'System.Collections.Generic.List[string]'
 try{
  foreach($name in @('BITS','wuauserv')){
   $service=Get-Service -Name $name -ErrorAction Stop
   if($service.Status -eq 'Running'){$restore.Add($name);Stop-Service -Name $name -ErrorAction Stop;$service.WaitForStatus('Stopped',[timespan]::FromSeconds(30))}
   elseif($service.Status -ne 'Stopped'){throw "$name 服务正在切换状态，下载缓存未清理。"}
  }
  if(@(Get-Service BITS,wuauserv | Where-Object Status -ne 'Stopped').Count -or (Get-Process TiWorker,TrustedInstaller,MoUsoCoreWorker -ErrorAction SilentlyContinue)){throw '更新仍在运行，下载缓存未清理。'}
  Remove-CacheFiles (Join-Path $env:WINDIR 'SoftwareDistribution\Download')
 }finally{
  $restoreErrors=New-Object 'System.Collections.Generic.List[string]'
  foreach($name in $restore){try{Start-Service -Name $name -ErrorAction Stop}catch{$restoreErrors.Add($name+'：'+$_.Exception.Message)}}
  if($restoreErrors.Count){throw ('恢复更新服务失败：'+($restoreErrors -join '；'))}
 }
}


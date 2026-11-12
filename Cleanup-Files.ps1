function Assert-Root($root) {
 $full=[IO.Path]::GetFullPath($root).TrimEnd('\'); $windows=[IO.Path]::GetFullPath($env:WINDIR).TrimEnd('\')
 $approved=($full -match '^C:\\Users\\[^\\]+\\AppData\\Local\\Temp(?:\\|$)')
 foreach($scope in @(($windows+'\Temp'), ($windows+'\SoftwareDistribution\Download'))) { if($full.Equals($scope,[StringComparison]::OrdinalIgnoreCase) -or $full.StartsWith($scope+'\',[StringComparison]::OrdinalIgnoreCase)){$approved=$true} }
 if(-not $full.StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase) -or -not $approved){throw '目标不在指定的 C 盘临时缓存目录内。'}
 $p=Get-Item -LiteralPath $full -Force -ErrorAction Stop
 if(-not $p.PSIsContainer){throw '目标不是目录。'}
 while($null -ne $p){if($p.Attributes -band [IO.FileAttributes]::ReparsePoint){throw '链接目录，跳过。'};$p=$p.Parent}
 return $full
}
function Remove-CacheFiles($root) {
 $root=Assert-Root $root; $lastPulse=Get-Date
 $queue=New-Object 'System.Collections.Generic.Queue[string]'; $queue.Enqueue($root)
 $dirs=New-Object 'System.Collections.Generic.List[string]'
 $details=New-Object 'System.Collections.Generic.List[string]'
 $count=0;$skipped=0;$empty=0;[long]$bytes=0
 while($queue.Count -gt 0){
  $dir=$queue.Dequeue()
  try{
   $dir=Assert-Root $dir
   if($dir -ne $root -and -not $dir.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)){throw '目录越界。'}
   $items=@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop)
  }catch{$skipped++;if($details.Count -lt 20){$details.Add($dir+'：'+$_.Exception.Message)};continue}
  foreach($f in $items){
   if(((Get-Date)-$lastPulse).TotalSeconds -ge 2){Write-ProgressState;$lastPulse=Get-Date}
   if($f.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::System)){$skipped++;if($details.Count -lt 20){$details.Add($f.FullName+'：链接或系统属性')};continue}
   if($f.PSIsContainer){$dirs.Add($f.FullName);$queue.Enqueue($f.FullName);continue}
   try{
    [void](Assert-Root $f.DirectoryName)
    $fresh=Get-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
    if($fresh.PSIsContainer -or ($fresh.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::System))){throw '属性已变化，跳过。'}
    $length=$fresh.Length;Remove-Item -LiteralPath $fresh.FullName -Force -ErrorAction Stop;$count++;$bytes+=$length
   }catch{$skipped++;if($details.Count -lt 20){$details.Add($f.FullName+'：'+$_.Exception.Message)}}
  }
 }
 for($i=$dirs.Count-1;$i -ge 0;$i--){
  try{$dir=Assert-Root $dirs[$i];if(@(Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop).Count -eq 0){[IO.Directory]::Delete($dir,$false);$empty++}}
  catch{$skipped++;if($details.Count -lt 20){$details.Add($dirs[$i]+'：'+$_.Exception.Message)}}
 }
 if($null -ne $script:cleanupMetrics){$script:cleanupMetrics.DeletedFiles+=$count;$script:cleanupMetrics.DeletedBytes+=$bytes;$script:cleanupMetrics.Skipped+=$skipped;$script:cleanupMetrics.EmptyDirectories+=$empty}
 '删除 {0} 个文件（逻辑大小 {1}），移除 {2} 个空目录，跳过 {3} 项；无文件年龄限制。' -f $count,(Format-Space $bytes),$empty,$skipped
 if($details.Count){'跳过详情（最多 20 项）：'+($details -join '；')}
}

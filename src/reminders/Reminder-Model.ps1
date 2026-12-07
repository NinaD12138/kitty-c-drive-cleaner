function New-ReminderItem([string]$kind='Custom',[string]$name='我的提醒') {
 $minutes=if($kind -eq 'Eye'){45}elseif($kind -eq 'Water'){60}elseif($kind -eq 'Exercise'){90}else{60}
 $duration=if($kind -eq 'Eye'){300}elseif($kind -eq 'Exercise'){180}else{60}
 [pscustomobject]@{Id=[guid]::NewGuid().ToString('N');Name=$name;Message='';Kind=$kind;Enabled=$true;Schedule='Interval';IntervalMinutes=$minutes;Times='09:00, 14:00';DailyLimit=$(if($kind -eq 'Water'){8}else{0});DurationSeconds=$duration}
}
function New-ReminderConfig {
 [pscustomobject]@{Version=1;Enabled=$true;Sound=$false;PauseUntilUtc='';Items=@((New-ReminderItem Eye '极目远眺'),(New-ReminderItem Water '提醒喝水'),(New-ReminderItem Exercise '提醒运动'))}
}
function Test-ReminderItem($item) {
 if(-not $item.Id -or $item.Id -notmatch '^[a-fA-F0-9]{32}$') { throw '提醒编号无效。' }
 if(-not $item.Name -or $item.Name.Length -gt 40) { throw '提醒名称需为 1 至 40 个字。' }
 if($item.Message.Length -gt 200) { throw '提醒内容最多 200 个字。' }
 if($item.Kind -notin @('Eye','Water','Exercise','Custom')) { throw '提醒场景无效。' }
 if($item.Schedule -notin @('Interval','Daily')) { throw '提醒方式无效。' }
 if([int]$item.IntervalMinutes -lt 1 -or [int]$item.IntervalMinutes -gt 1440) { throw '间隔需为 1 至 1440 分钟。' }
 if([int]$item.DailyLimit -lt 0 -or [int]$item.DailyLimit -gt 100) { throw '每日次数上限需为 0 至 100，0 表示不限。' }
 if([int]$item.DurationSeconds -lt 10 -or [int]$item.DurationSeconds -gt 3600) { throw '场景时长需在 10 秒至 60 分钟之间。' }
 if($item.Schedule -eq 'Daily') {
  $times=@($item.Times -split '[,，;；\s]+' | Where-Object {$_})
  if(-not $times.Count -or $times.Count -gt 24) { throw '请填写 1 至 24 个时间，例如 09:00, 14:00。' }
  foreach($time in $times) { if($time -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw '定时时间请使用 24 小时制 HH:mm，例如 09:30。' } }
 }
}
function Get-ReminderNextUtc($item,[datetime]$nowUtc) {
 if($item.Schedule -eq 'Interval') { return $nowUtc.AddMinutes([int]$item.IntervalMinutes) }
 $local=$nowUtc.ToLocalTime()
 $times=@($item.Times -split '[,，;；\s]+' | Where-Object {$_} | Sort-Object -Unique)
 foreach($time in $times) {
  $parts=$time.Split(':'); $candidate=$local.Date.AddHours([int]$parts[0]).AddMinutes([int]$parts[1])
  if($candidate -gt $local) { return $candidate.ToUniversalTime() }
 }
 $parts=$times[0].Split(':')
 return $local.Date.AddDays(1).AddHours([int]$parts[0]).AddMinutes([int]$parts[1]).ToUniversalTime()
}
function Get-ReminderRecord($item,[hashtable]$records,[datetime]$nowUtc) {
 if(-not $records.ContainsKey($item.Id)) {
  $records[$item.Id]=[pscustomobject]@{NextUtc=(Get-ReminderNextUtc $item $nowUtc).ToString('o');Day=$nowUtc.ToLocalTime().ToString('yyyy-MM-dd');Count=0;LastOutcome='';LastShownUtc=''}
 }
 $record=$records[$item.Id]
 $day=$nowUtc.ToLocalTime().ToString('yyyy-MM-dd')
 if($record.Day -ne $day) {$record.Day=$day;$record.Count=0}
 return $record
}
function Get-DueReminderIds($config,[hashtable]$records,[datetime]$nowUtc,[string[]]$queued=@()) {
 if(-not $config.Enabled) { return }
 if($config.PauseUntilUtc -and ([datetime]$config.PauseUntilUtc).ToUniversalTime() -gt $nowUtc) { return }
 foreach($item in @($config.Items)) {
  if(-not $item.Enabled) { continue }
  $record=Get-ReminderRecord $item $records $nowUtc
  if($queued -contains $item.Id) { continue }
  if([int]$item.DailyLimit -gt 0 -and [int]$record.Count -ge [int]$item.DailyLimit) { continue }
  $due=([datetime]$record.NextUtc).ToUniversalTime()
  if($due -gt $nowUtc) { continue }
  if($item.Schedule -eq 'Daily' -and ($nowUtc-$due).TotalMinutes -gt 30) { $record.NextUtc=(Get-ReminderNextUtc $item $nowUtc).ToString('o'); continue }
  $item.Id
 }
}
function Get-ReminderTimeline($item) {
 switch($item.Kind) {
  'Eye' { @([pscustomobject]@{Key='climb';Title='换上登山装，出发';Seconds=6},[pscustomobject]@{Key='sunrise';Title='站在山顶，看旭日东升';Seconds=10},[pscustomobject]@{Key='meditate';Title='坐下来，慢慢呼吸';Seconds=[int]$item.DurationSeconds}) }
  'Water' { @([pscustomobject]@{Key='wave';Title='来喝一杯水吧';Seconds=5},[pscustomobject]@{Key='fill';Title='接一杯冰镇柠檬水';Seconds=3},[pscustomobject]@{Key='drink';Title='喝水时间';Seconds=6},[pscustomobject]@{Key='return';Title='喝好啦，回去继续';Seconds=3}) }
  'Exercise' { $part=[double]$item.DurationSeconds/4; @([pscustomobject]@{Key='cat';Title='普拉提 · 舒展脊背';Seconds=$part},[pscustomobject]@{Key='side';Title='普拉提 · 侧卧抬腿';Seconds=$part},[pscustomobject]@{Key='bridge';Title='普拉提 · 臀桥';Seconds=$part},[pscustomobject]@{Key='stretch';Title='普拉提 · 坐姿舒展';Seconds=$part}) }
  default { @([pscustomobject]@{Key='custom';Title=$item.Name;Seconds=[int]$item.DurationSeconds}) }
 }
}
function Get-ReminderFrame($timeline,[double]$elapsed) {
 [double]$total=0;foreach($stage in $timeline){$total+=$stage.Seconds}
 if($elapsed -ge $total){return [pscustomobject]@{Finished=$true;Remaining=0;Total=$total}}
 [double]$start=0
 foreach($stage in $timeline) {
  if($elapsed -lt $start+[double]$stage.Seconds) { return [pscustomobject]@{Finished=$false;Stage=$stage;Local=[Math]::Max(0,$elapsed-$start);Progress=[Math]::Max(0,($elapsed-$start)/[double]$stage.Seconds);Remaining=[Math]::Ceiling($total-$elapsed);StageRemaining=[Math]::Ceiling($start+[double]$stage.Seconds-$elapsed);Total=$total} }
  $start+=[double]$stage.Seconds
 }
}
function Format-ReminderCountdown([double]$seconds) { $seconds=[Math]::Max(0,[Math]::Ceiling($seconds)); '{0:00}:{1:00}' -f [Math]::Floor($seconds/60),($seconds%60) }

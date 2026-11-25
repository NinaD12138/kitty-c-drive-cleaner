. (Join-Path $base 'Reminder-Model.ps1')
. (Join-Path $base 'Reminder-Scenes.ps1')
$script:reminderConfigPath=Join-Path $dataRoot 'reminders.json';$script:reminderStatePath=Join-Path $dataRoot 'reminder-state.json'
$script:reminderRecords=@{};$script:reminderQueue=New-Object 'System.Collections.Generic.Queue[string]';$script:queuedReminders=@{}
$script:activeReminder=$null;$script:reminderSettingsWindow=$null
try {
 $script:reminderConfig=Get-Content -LiteralPath $script:reminderConfigPath -Raw -ErrorAction Stop | ConvertFrom-Json
 if($script:reminderConfig.Version -ne 1) {throw 'Unknown settings version'}
 foreach($item in @($script:reminderConfig.Items)) {Test-ReminderItem $item}
} catch {$script:reminderConfig=New-ReminderConfig}
try {
 $saved=Get-Content -LiteralPath $script:reminderStatePath -Raw -ErrorAction Stop | ConvertFrom-Json
 foreach($property in $saved.PSObject.Properties){try{[void]([datetime]$property.Value.NextUtc);if([int]$property.Value.Count -ge 0){$script:reminderRecords[$property.Name]=$property.Value}}catch{}}
} catch {}
function Save-ReminderConfig {Write-JsonAtomic $script:reminderConfigPath $script:reminderConfig}
function Save-ReminderState {
 try {Write-JsonAtomic $script:reminderStatePath $script:reminderRecords} catch {$script:reminderSaveError=$_.Exception.Message}
}
foreach($item in @($script:reminderConfig.Items)) {[void](Get-ReminderRecord $item $script:reminderRecords ([datetime]::UtcNow))}
function Start-ReminderAnimation($item,[bool]$preview=$false) {
 if($script:activeReminder -or $script:promptOpen){return $false}
 try {
  $assets=switch($item.Kind){'Eye'{@('mountain','hiker-atlas')}'Water'{@('water-room','water-atlas')}'Exercise'{@('gym','pilates-atlas')}default{@()}}
  foreach($asset in $assets){[void](Get-ReminderBitmap $asset)}
  if($clickTimer){$clickTimer.Stop()}
  $script:acting=$false;$action.Stop();$action.Visibility='Collapsed';$idle.Visibility='Visible';$idle.Pause()
  $script:reminderOldWidth=$pet.Width;$script:reminderOldHeight=$pet.Height
  $pet.Left=[Math]::Max([Windows.SystemParameters]::WorkArea.Left,[Math]::Min($pet.Left,[Windows.SystemParameters]::WorkArea.Right-$pet.Width))
  $pet.Top=[Math]::Max([Windows.SystemParameters]::WorkArea.Top,[Math]::Min($pet.Top,[Windows.SystemParameters]::WorkArea.Bottom-$pet.Height))
  $status.Parent.RowDefinitions[0].Height=New-Object Windows.GridLength(62)
  $status.Visibility='Collapsed';$script:reminderStatus.Visibility='Visible';$script:reminderView.Visibility='Visible';$script:reminderSkip.Visibility='Visible'
  $script:activeReminder=[pscustomobject]@{Item=$item;Preview=$preview;Timeline=@(Get-ReminderTimeline $item);Clock=[Diagnostics.Stopwatch]::StartNew()}
  if(-not $preview) {
   $record=Get-ReminderRecord $item $script:reminderRecords ([datetime]::UtcNow)
   $record.Count=[int]$record.Count+1;$record.LastShownUtc=[datetime]::UtcNow.ToString('o');$record.LastOutcome='Playing';Save-ReminderState
  }
  Draw-ReminderFrame $item (Get-ReminderFrame $script:activeReminder.Timeline 0)
  if($script:reminderConfig.Sound){[System.Media.SystemSounds]::Asterisk.Play()}
  $script:reminderFrameTimer.Start();return $true
 } catch {
  $detail=$_ | Out-String
  try {[IO.File]::WriteAllText((Join-Path $dataRoot 'reminder-error.txt'),$detail,(New-Object Text.UTF8Encoding($true)))}catch{}
  if($script:activeReminder){Stop-ReminderAnimation 'Failed'}
  [void][Windows.MessageBox]::Show('提醒动画未能播放：'+$_.Exception.Message,'提醒播放错误');return $false
 }
}
function Stop-ReminderAnimation([string]$outcome='Skipped') {
 if(-not $script:activeReminder){return}
 $active=$script:activeReminder;$script:activeReminder=$null;$active.Clock.Stop();$script:reminderFrameTimer.Stop()
 if(-not $active.Preview -and $script:reminderRecords.ContainsKey($active.Item.Id)){$script:reminderRecords[$active.Item.Id].LastOutcome=$outcome;Save-ReminderState}
 $script:reminderView.Visibility='Collapsed';$script:reminderSkip.Visibility='Collapsed';$script:reminderStatus.Visibility='Collapsed';$status.Visibility='Visible'
 $status.Parent.RowDefinitions[0].Height=New-Object Windows.GridLength(62)
 $pet.Width=$script:reminderOldWidth;$pet.Height=$script:reminderOldHeight
 $pet.Left=[Math]::Max([Windows.SystemParameters]::WorkArea.Left,[Math]::Min($pet.Left,[Windows.SystemParameters]::WorkArea.Right-$pet.Width))
 $pet.Top=[Math]::Max([Windows.SystemParameters]::WorkArea.Top,[Math]::Min($pet.Top,[Windows.SystemParameters]::WorkArea.Bottom-$pet.Height))
 Restore-Idle
}
function Invoke-ReminderScheduler {
 $now=[datetime]::UtcNow
 if(-not $script:reminderConfig.Enabled){return}
 if($script:reminderConfig.PauseUntilUtc -and ([datetime]$script:reminderConfig.PauseUntilUtc).ToUniversalTime() -gt $now){return}
 $queued=@($script:queuedReminders.Keys)
 if($script:activeReminder){$queued+=@($script:activeReminder.Item.Id)}
 foreach($id in @(Get-DueReminderIds $script:reminderConfig $script:reminderRecords $now $queued)) {
  $item=@($script:reminderConfig.Items | Where-Object Id -eq $id)[0]
  $script:reminderQueue.Enqueue($id);$script:queuedReminders[$id]=$true
  $script:reminderRecords[$id].NextUtc=(Get-ReminderNextUtc $item $now).ToString('o')
 }
 if($script:activeReminder -or $script:promptOpen -or $script:pendingDeep){return}
 while($script:reminderQueue.Count -gt 0) {
  $id=$script:reminderQueue.Dequeue();[void]$script:queuedReminders.Remove($id)
  $item=@($script:reminderConfig.Items | Where-Object {$_.Id -eq $id -and $_.Enabled}) | Select-Object -First 1
  if(-not $item){continue}
  $record=Get-ReminderRecord $item $script:reminderRecords $now
  if([int]$item.DailyLimit -gt 0 -and [int]$record.Count -ge [int]$item.DailyLimit){continue}
  [void](Start-ReminderAnimation $item);break
 }
}
function Pause-Reminders {
 $script:reminderConfig.PauseUntilUtc=[datetime]::UtcNow.AddHours(1).ToString('o')
 $script:reminderQueue.Clear();$script:queuedReminders.Clear()
 if($script:activeReminder){Stop-ReminderAnimation 'Skipped'}
 Save-ReminderConfig
}
function Resume-Reminders {$script:reminderConfig.Enabled=$true;$script:reminderConfig.PauseUntilUtc='';Save-ReminderConfig}
Initialize-ReminderCanvas
$script:reminderFrameTimer=New-Object Windows.Threading.DispatcherTimer;$script:reminderFrameTimer.Interval=[timespan]::FromMilliseconds(50)
$script:reminderFrameTimer.Add_Tick({
 if(-not $script:activeReminder){return}
 try {
  $frame=Get-ReminderFrame $script:activeReminder.Timeline $script:activeReminder.Clock.Elapsed.TotalSeconds
  if($frame.Finished){Stop-ReminderAnimation 'Completed'}else{Draw-ReminderFrame $script:activeReminder.Item $frame}
 } catch {
  $detail=$_ | Out-String;Stop-ReminderAnimation 'Failed'
  try{[IO.File]::WriteAllText((Join-Path $dataRoot 'reminder-error.txt'),$detail,(New-Object Text.UTF8Encoding($true)))}catch{}
 }
})
$script:reminderSchedulerTimer=New-Object Windows.Threading.DispatcherTimer;$script:reminderSchedulerTimer.Interval=[timespan]::FromSeconds(1)
$script:reminderSchedulerTimer.Add_Tick({Invoke-ReminderScheduler;if($script:reminderSettingsWindow -and $script:reminderSettingsWindow.IsVisible -and ((Get-Date)-$script:reminderSettingsRefresh).TotalSeconds -ge 5){Refresh-ReminderSettings;$script:reminderSettingsRefresh=Get-Date}})
$script:reminderSettingsRefresh=Get-Date
. (Join-Path $base 'Reminder-Settings.ps1')

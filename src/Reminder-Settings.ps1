function Get-ReminderEditorItem {
 $kind=@('Eye','Water','Exercise','Custom')[[Math]::Max(0,$script:rsKind.SelectedIndex)]
 $item=New-ReminderItem $kind $script:rsName.Text.Trim()
 if($script:rsEditingId){$item.Id=$script:rsEditingId}
 $item.Message=$script:rsMessage.Text.Trim();$item.Enabled=[bool]$script:rsItemEnabled.IsChecked
 $item.Schedule=if($script:rsSchedule.SelectedIndex -eq 1){'Daily'}else{'Interval'}
 [int]$interval=0;[int]$limit=0;[double]$minutes=0
 if(-not [int]::TryParse($script:rsInterval.Text,[ref]$interval)){throw '间隔请输入整数分钟。'}
 if(-not [int]::TryParse($script:rsLimit.Text,[ref]$limit)){throw '每日次数上限请输入整数，0 为不限。'}
 if(-not [double]::TryParse($script:rsDuration.Text,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$minutes)){throw '持续时长请输入分钟数，例如 3 或 5。'}
 $item.IntervalMinutes=$interval;$item.DailyLimit=$limit;$item.Times=$script:rsTimes.Text.Trim();$item.DurationSeconds=[int][Math]::Round($minutes*60)
 Test-ReminderItem $item;return $item
}
function Fill-ReminderEditor($item) {
 $script:rsEditingId=if($item){$item.Id}else{$null}
 if(-not $item){$item=New-ReminderItem Custom '我的提醒'}
 $script:rsName.Text=$item.Name;$script:rsMessage.Text=$item.Message;$script:rsItemEnabled.IsChecked=$item.Enabled
 $script:rsKind.SelectedIndex=[array]::IndexOf(@('Eye','Water','Exercise','Custom'),$item.Kind)
 $script:rsSchedule.SelectedIndex=if($item.Schedule -eq 'Daily'){1}else{0}
 $script:rsInterval.Text=[string]$item.IntervalMinutes;$script:rsTimes.Text=$item.Times;$script:rsLimit.Text=[string]$item.DailyLimit
 $script:rsDuration.Text=([double]$item.DurationSeconds/60).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
 $script:rsDuration.IsEnabled=($item.Kind -ne 'Water')
}
function Refresh-ReminderSettings {
 if(-not $script:reminderSettingsWindow -or -not $script:reminderSettingsWindow.IsVisible){return}
 $selected=$script:rsEditingId;$now=[datetime]::UtcNow
 $rows=@(foreach($item in @($script:reminderConfig.Items)){
  $record=Get-ReminderRecord $item $script:reminderRecords $now
  $scene=switch($item.Kind){'Eye'{'远眺与冥想'}'Water'{'柠檬水'}'Exercise'{'普拉提'}default{'文字提醒'}}
  $schedule=if($item.Schedule -eq 'Daily'){'每天 '+$item.Times}else{'每 '+$item.IntervalMinutes+' 分钟'}
  $quota=if([int]$item.DailyLimit -eq 0){'不限'}else{[string]$item.DailyLimit}
  $next=if(-not $item.Enabled){'已关闭'}elseif([int]$item.DailyLimit -gt 0 -and [int]$record.Count -ge [int]$item.DailyLimit){'今日已到上限'}else{([datetime]$record.NextUtc).ToLocalTime().ToString('MM-dd HH:mm')}
  [pscustomobject]@{Id=$item.Id;Name=$item.Name;Scene=$scene;Schedule=$schedule;Count=([string]$record.Count+' / '+$quota);Next=$next}
 })
 $script:rsList.ItemsSource=$rows
 if($selected){$script:rsList.SelectedItem=@($rows | Where-Object Id -eq $selected) | Select-Object -First 1}
 $script:rsStatus.Text=if(-not $script:reminderConfig.Enabled){'提醒总开关已关闭。'}elseif($script:reminderConfig.PauseUntilUtc -and ([datetime]$script:reminderConfig.PauseUntilUtc).ToUniversalTime() -gt $now){'已暂停到 '+([datetime]$script:reminderConfig.PauseUntilUtc).ToLocalTime().ToString('HH:mm')}else{'到点自动播放，多个提醒会排队；右下角可随时跳过。'}
}
function Show-ReminderSettings {
 if($script:reminderSettingsWindow -and $script:reminderSettingsWindow.IsVisible){[void]$script:reminderSettingsWindow.Activate();return}
 [xml]$markup=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Kitty · 番茄时钟与提醒" Width="1000" Height="720" MinWidth="860" MinHeight="620" WindowStartupLocation="CenterScreen" Background="#FFF7FA" FontFamily="Microsoft YaHei UI" FontSize="13">
 <Grid Margin="22"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,15"><TextBlock Text="让 Kitty 陪你照顾自己" FontSize="25" Foreground="#A33865"/><WrapPanel Margin="0,14,0,0"><CheckBox x:Name="GlobalEnabled" Content="开启提醒" Margin="0,0,22,0"/><CheckBox x:Name="Sound" Content="播放提示音" Margin="0,0,22,0"/><Button x:Name="Pause" Content="暂停 1 小时" Padding="10,5" Margin="0,0,10,0"/><Button x:Name="Resume" Content="恢复提醒" Padding="10,5"/></WrapPanel></StackPanel>
  <Grid Grid.Row="1"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="325"/></Grid.ColumnDefinitions>
   <Grid Margin="0,0,18,0"><Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DataGrid x:Name="List" AutoGenerateColumns="False" IsReadOnly="True" SelectionMode="Single" CanUserAddRows="False" GridLinesVisibility="Horizontal" RowHeight="38"><DataGrid.Columns><DataGridTextColumn Header="提醒项目" Binding="{Binding Name}" Width="135"/><DataGridTextColumn Header="时间安排" Binding="{Binding Schedule}" Width="160"/><DataGridTextColumn Header="今日次数" Binding="{Binding Count}" Width="90"/><DataGridTextColumn Header="下次出现" Binding="{Binding Next}" Width="120"/></DataGrid.Columns></DataGrid>
    <WrapPanel Grid.Row="1" Margin="0,12,0,10"><Button x:Name="New" Content="添加提醒" Padding="12,8" Margin="0,0,8,0"/><Button x:Name="Delete" Content="删除所选" Padding="12,8" Margin="0,0,8,0"/><Button x:Name="ResetCount" Content="重置今日次数" Padding="12,8"/></WrapPanel>
    <TextBlock Grid.Row="2" Text="次数按实际出现计算；跳过也计一次，预览不计次。定时采用电脑本地时间，关闭桌宠后不提醒。" Foreground="#806978" TextWrapping="Wrap"/>
   </Grid>
   <Border Grid.Column="1" Background="#FFEDF4" CornerRadius="16" Padding="18"><Grid><Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel>
    <TextBlock Text="设置这个提醒" FontSize="20" Foreground="#A33865" Margin="0,0,0,14"/>
    <TextBlock Text="名称"/><TextBox x:Name="Name" Margin="0,5,0,12" Padding="6" MaxLength="40"/>
    <CheckBox x:Name="ItemEnabled" Content="启用此项" Margin="0,0,0,12"/>
    <TextBlock Text="场景"/><ComboBox x:Name="Kind" Margin="0,5,0,12" Padding="5"><ComboBoxItem Content="极目远眺 · 日出与冥想"/><ComboBoxItem Content="提醒喝水 · 冰镇柠檬水"/><ComboBoxItem Content="提醒运动 · 普拉提"/><ComboBoxItem Content="自己的文字提醒"/></ComboBox>
    <TextBlock Text="出现方式"/><ComboBox x:Name="Schedule" Margin="0,5,0,10" Padding="5"><ComboBoxItem Content="按间隔重复"/><ComboBoxItem Content="每天定时出现"/></ComboBox>
    <TextBlock Text="间隔（分钟）"/><TextBox x:Name="Interval" Margin="0,5,0,10" Padding="6"/>
    <TextBlock Text="定时时间，如 09:00, 14:00"/><TextBox x:Name="Times" Margin="0,5,0,10" Padding="6"/>
    <TextBlock Text="每日出现次数上限（0 为不限）"/><TextBox x:Name="Limit" Margin="0,5,0,10" Padding="6"/>
    <TextBlock Text="冥想 / 运动 / 文字持续时长（分钟）" TextWrapping="Wrap"/><TextBox x:Name="Duration" Margin="0,5,0,10" Padding="6"/>
    <TextBlock Text="提醒内容"/><TextBox x:Name="Message" Margin="0,5,0,14" Padding="6" Height="60" TextWrapping="Wrap" AcceptsReturn="True" MaxLength="200"/>
   </StackPanel></ScrollViewer><StackPanel Grid.Row="1" Margin="0,14,0,0"><WrapPanel><Button x:Name="Save" Content="保存提醒" Padding="15,9" Margin="0,0,10,0" Background="#FFD0E3"/><Button x:Name="Preview" Content="预览动画" Padding="15,9"/></WrapPanel>
    <TextBlock Text="远眺默认冥想 5 分钟，运动默认 3 分钟；喝水流程固定约 17 秒。预览可随时跳过。" TextWrapping="Wrap" Foreground="#806978" Margin="0,12,0,0"/>
   </StackPanel></Grid></Border>
  </Grid>
  <TextBlock x:Name="Status" Grid.Row="2" Margin="0,14,0,0" Foreground="#A33865" TextWrapping="Wrap"/>
 </Grid>
</Window>
'@
 $script:reminderSettingsWindow=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
 foreach($name in @('GlobalEnabled','Sound','Pause','Resume','List','New','Delete','ResetCount','Name','ItemEnabled','Kind','Schedule','Interval','Times','Limit','Duration','Message','Save','Preview','Status')){Set-Variable -Scope Script -Name ('rs'+$name) -Value $script:reminderSettingsWindow.FindName($name)}
 $script:rsGlobalEnabled.IsChecked=$script:reminderConfig.Enabled;$script:rsSound.IsChecked=$script:reminderConfig.Sound
 $script:rsEditingId=$null
 $script:rsList.Add_SelectionChanged({
  if($script:rsList.SelectedItem -and $script:rsList.SelectedItem.Id -ne $script:rsEditingId){$id=$script:rsList.SelectedItem.Id;Fill-ReminderEditor (@($script:reminderConfig.Items | Where-Object Id -eq $id)[0])}
 })
 $script:rsNew.Add_Click({$script:rsList.SelectedItem=$null;Fill-ReminderEditor $null;$script:rsStatus.Text='填写右侧内容，再点击保存提醒。'})
 $script:rsSchedule.Add_SelectionChanged({$script:rsInterval.IsEnabled=($script:rsSchedule.SelectedIndex -ne 1);$script:rsTimes.IsEnabled=($script:rsSchedule.SelectedIndex -eq 1)})
 $script:rsKind.Add_SelectionChanged({$script:rsDuration.IsEnabled=($script:rsKind.SelectedIndex -ne 1);if($script:rsKind.SelectedIndex -eq 0){$script:rsDuration.Text='5'}elseif($script:rsKind.SelectedIndex -eq 2){$script:rsDuration.Text='3'}else{$script:rsDuration.Text='1'}})
 $script:rsSave.Add_Click({
  try {
   $item=Get-ReminderEditorItem
   $found=$false;$items=@(foreach($old in @($script:reminderConfig.Items)){if($old.Id -eq $item.Id){$found=$true;$item}else{$old}})
   if(-not $found){$items+=@($item)}
   $script:reminderConfig.Items=$items;Save-ReminderConfig
   $record=Get-ReminderRecord $item $script:reminderRecords ([datetime]::UtcNow);$record.NextUtc=(Get-ReminderNextUtc $item ([datetime]::UtcNow)).ToString('o');Save-ReminderState
   if($script:activeReminder -and $script:activeReminder.Item.Id -eq $item.Id -and -not $item.Enabled){Stop-ReminderAnimation 'Skipped'}
   Fill-ReminderEditor $item;Refresh-ReminderSettings;$script:rsStatus.Text='已保存。下一次提醒按新的时间安排出现。'
  } catch {[void][Windows.MessageBox]::Show($_.Exception.Message,'提醒设置未保存')}
 })
 $script:rsPreview.Add_Click({
  try{if($script:activeReminder){throw '请先跳过当前提醒，再预览。'};$item=Get-ReminderEditorItem;[void](Start-ReminderAnimation $item $true)}catch{[void][Windows.MessageBox]::Show($_.Exception.Message,'暂时无法预览')}
 })
 $script:rsDelete.Add_Click({
  if(-not $script:rsEditingId){return};$id=$script:rsEditingId
  if($script:activeReminder -and $script:activeReminder.Item.Id -eq $id){Stop-ReminderAnimation 'Skipped'}
  $script:reminderConfig.Items=@($script:reminderConfig.Items | Where-Object Id -ne $id);[void]$script:reminderRecords.Remove($id)
  Save-ReminderConfig;Save-ReminderState;Fill-ReminderEditor $null;Refresh-ReminderSettings
 })
 $script:rsResetCount.Add_Click({if($script:rsEditingId -and $script:reminderRecords.ContainsKey($script:rsEditingId)){$script:reminderRecords[$script:rsEditingId].Count=0;Save-ReminderState;Refresh-ReminderSettings}})
 $script:rsGlobalEnabled.Add_Click({$script:reminderConfig.Enabled=[bool]$script:rsGlobalEnabled.IsChecked;if(-not $script:reminderConfig.Enabled){$script:reminderQueue.Clear();$script:queuedReminders.Clear();if($script:activeReminder){Stop-ReminderAnimation 'Skipped'}};Save-ReminderConfig;Refresh-ReminderSettings})
 $script:rsSound.Add_Click({$script:reminderConfig.Sound=[bool]$script:rsSound.IsChecked;Save-ReminderConfig})
 $script:rsPause.Add_Click({Pause-Reminders;Refresh-ReminderSettings})
 $script:rsResume.Add_Click({Resume-Reminders;$script:rsGlobalEnabled.IsChecked=$true;Refresh-ReminderSettings})
 $script:reminderSettingsWindow.Show();Refresh-ReminderSettings
 if(@($script:reminderConfig.Items).Count){$script:rsList.SelectedIndex=0}else{Fill-ReminderEditor $null}
}

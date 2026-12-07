function Get-TargetDrives($drives=[IO.DriveInfo]::GetDrives()) {
 foreach($drive in $drives) {
  try {
   if(-not $drive.IsReady -or $drive.DriveType -ne [IO.DriveType]::Fixed -or $drive.Name -ieq 'C:\' -or $drive.Name -notmatch '^[A-Za-z]:\\$') { continue }
   [pscustomobject]@{Path=$drive.Name;Label=($drive.VolumeLabel+' ('+$drive.Name.TrimEnd('\')+')').Trim();Free=[long]$drive.AvailableFreeSpace}
  } catch {}
 }
}
function Show-TargetPicker([switch]$SelfTest) {
 [xml]$markup=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="选择其他盘的位置" Width="600" Height="550" WindowStartupLocation="CenterScreen" Background="#FFF7FA" FontFamily="Microsoft YaHei UI">
 <Grid Margin="22"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,15"><TextBlock Text="2  选择其他盘的位置" FontSize="23" Foreground="#A33865"/><TextBlock Text="展开磁盘选择文件夹，也可以直接选择磁盘。" Margin="0,8,0,0"/></StackPanel>
  <TreeView x:Name="Folders" Grid.Row="1" Padding="10" BorderBrush="#EFCDDA"/>
  <TextBlock x:Name="ChosenPath" Grid.Row="2" Text="请在此电脑下选择一个位置。" TextWrapping="Wrap" Margin="0,12,0,12"/>
  <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right"><Button x:Name="CancelTarget" Content="取消" Padding="18,9" Margin="0,0,10,0"/><Button x:Name="AcceptTarget" Content="选择此位置" Padding="18,9" Background="#FFDCEB" IsEnabled="False"/></StackPanel>
 </Grid>
</Window>
'@
 $dialog=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
 $tree=$dialog.FindName('Folders'); $chosen=$dialog.FindName('ChosenPath'); $accept=$dialog.FindName('AcceptTarget')
 $computer=New-Object Windows.Controls.TreeViewItem; $computer.Header='此电脑'; $computer.IsExpanded=$true; [void]$tree.Items.Add($computer)
 $script:selectedDestination=$null
 $expand={
  param($sender,$eventArgs)
  if($eventArgs.OriginalSource -ne $sender -or -not $sender.Tag -or $sender.Items.Count -ne 1 -or $sender.Items[0] -isnot [string]) { return }
  $sender.Items.Clear()
  try {
   foreach($folder in @(Get-ChildItem -LiteralPath ([string]$sender.Tag) -Directory -Force -ErrorAction Stop | Sort-Object Name)) {
    if(([long]$folder.Attributes -band 0x441406) -ne 0) { continue }
    $child=New-Object Windows.Controls.TreeViewItem; $child.Header=$folder.Name; $child.Tag=$folder.FullName
    [void]$child.Items.Add('加载'); $child.Add_Expanded($expand); [void]$sender.Items.Add($child)
   }
  } catch { $chosen.Text='部分文件夹不可访问，可选择其他位置。' }
 }
 foreach($drive in @(Get-TargetDrives)) {
  $node=New-Object Windows.Controls.TreeViewItem; $node.Header=$drive.Label+' · 可用 '+(Format-Space $drive.Free); $node.Tag=$drive.Path
  [void]$node.Items.Add('加载'); $node.Add_Expanded($expand); [void]$computer.Items.Add($node)
 }
 if($computer.Items.Count -eq 0) { $chosen.Text='没有可用的非 C 盘本地磁盘。请先准备其他磁盘。' }
 $tree.Add_SelectedItemChanged({
  $node=$tree.SelectedItem; $accept.IsEnabled=$false; $script:selectedDestination=$null
  if($node -and $node.Tag) {
   $path=[string]$node.Tag
   if(Test-PlainPath $path) { $script:selectedDestination=$path; $chosen.Text='目标位置：'+$path; $accept.IsEnabled=$true }
   else { $chosen.Text='此文件夹不可用，请选择其他位置。' }
  }
 })
 $accept.Add_Click({ if($script:selectedDestination) { $dialog.DialogResult=$true } })
 $dialog.FindName('CancelTarget').Add_Click({ $dialog.DialogResult=$false })
 if($SelfTest) {
  $dialog.Show(); $dialog.UpdateLayout()
  if($tree.Items.Count -ne 1 -or $computer.Header -ne '此电脑') { throw 'Destination root incorrect' }
  foreach($node in $computer.Items) { if($node.Tag -ieq 'C:\') { throw 'C drive leaked into destination picker' } }
  if($computer.Items.Count -gt 0) {
   $first=$computer.Items[0]; $first.IsSelected=$true; $first.IsExpanded=$true; $dialog.UpdateLayout()
   if(-not $accept.IsEnabled -or $script:selectedDestination -ne $first.Tag) { throw 'Drive root selection failed' }
  }
  $result=[pscustomobject]@{Root='此电脑';DriveCount=$computer.Items.Count;CExcluded=$true}; $dialog.Close(); return $result
 }
 if($dialog.ShowDialog() -eq $true) { return $script:selectedDestination }
 return $null
}

param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'Cleanup-Files.ps1')
. (Join-Path $PSScriptRoot 'Old-Files.ps1')
[xml]$xml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Kitty · 自选旧文件" Width="1000" Height="650" MinWidth="750" MinHeight="500" WindowStartupLocation="CenterScreen" Background="#FFF5FA" FontFamily="Microsoft YaHei UI">
<Grid Margin="18"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
<StackPanel><TextBlock Text="自己选择要清理的下载文件" FontSize="23" Foreground="#8C2854"/><TextBlock Text="修改时间不等于最后使用时间；文件默认不选中。删除将永久移除文件，不进入回收站。" TextWrapping="Wrap" Margin="0,10"/><TextBlock x:Name="RootText" TextWrapping="Wrap"/></StackPanel>
<WrapPanel Grid.Row="1" Margin="0,12"><TextBlock Text="修改距今天数 ≥" VerticalAlignment="Center"/><TextBox x:Name="Days" Text="180" Width="65" Margin="8,0"/><Button x:Name="Scan" Content="扫描" Padding="12,6"/><Button x:Name="All" Content="全选扫描结果" Padding="12,6" Margin="8,0"/><Button x:Name="None" Content="取消选择" Padding="12,6"/><TextBlock Text="0 表示所有文件" Margin="10,0" VerticalAlignment="Center"/></WrapPanel>
<DataGrid x:Name="Files" Grid.Row="2" AutoGenerateColumns="False" CanUserAddRows="False" EnableRowVirtualization="True"><DataGrid.Columns><DataGridCheckBoxColumn Header="选择" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="50"/><DataGridTextColumn Header="大小" Binding="{Binding Size}" SortMemberPath="Bytes" IsReadOnly="True" Width="85"/><DataGridTextColumn Header="修改时间" Binding="{Binding Modified}" IsReadOnly="True" Width="155"/><DataGridTextColumn Header="完整路径" Binding="{Binding Path}" IsReadOnly="True" Width="*"/><DataGridTextColumn Header="状态" Binding="{Binding State}" IsReadOnly="True" Width="150"/></DataGrid.Columns></DataGrid>
<StackPanel Grid.Row="3" Margin="0,12,0,0"><TextBlock x:Name="Status" Text="先设置时间条件，再扫描。扫描不删除文件。" TextWrapping="Wrap"/><WrapPanel Margin="0,10,0,0"><Button x:Name="Delete" Content="删除选中文件" Padding="12,8"/><Button x:Name="Installer" Content="管理安装缓存" Padding="12,8" Margin="8,0"/><Button x:Name="Defender" Content="管理 Defender 隔离项" Padding="12,8"/></WrapPanel></StackPanel>
</Grid></Window>
'@
$window=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xml))
foreach($name in @('RootText','Days','Scan','All','None','Files','Status','Delete','Installer','Defender')) { Set-Variable -Name $name -Value $window.FindName($name) -Scope Script }
if($SelfTest){ 'PASS: old-file window loads.'; return }
$shell=New-Object -ComObject Shell.Application
$downloads=$shell.NameSpace('shell:Downloads').Self.Path
if(-not $downloads.StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase)) {
    [void][Windows.MessageBox]::Show('下载目录已在其他盘，无需为 C 盘清理此目录。','自选旧文件'); return
}
$null=Assert-CachePath $downloads $downloads
$RootText.Text=$downloads
$script:scanWorker=$null;$script:scanOperation=$null
$Scan.Add_Click({
    [int]$age=0
    if(-not [int]::TryParse($Days.Text,[ref]$age) -or $age -lt 0 -or $age -gt 36500){$Status.Text='请输入 0 到 36500 的天数。';return}
    $Scan.IsEnabled=$false;$Delete.IsEnabled=$false;$Files.ItemsSource=$null
    $Status.Text='正在扫描下载文件，可关闭此窗口取消。'
    try {
        $script:scanWorker=[powershell]::Create()
        [void]$script:scanWorker.AddScript({
            param($source,$folder,$days)
            . (Join-Path $source 'Cleanup-Files.ps1'); . (Join-Path $source 'Old-Files.ps1')
            Get-OldDownloadFiles -Root $folder -Days $days | Sort-Object Bytes -Descending
        }).AddArgument($PSScriptRoot).AddArgument($downloads).AddArgument($age)
        $script:scanOperation=$script:scanWorker.BeginInvoke()
    } catch {
        if($script:scanWorker){$script:scanWorker.Dispose()}
        $script:scanWorker=$null;$script:scanOperation=$null
        $Scan.IsEnabled=$true;$Delete.IsEnabled=$true;$Status.Text='无法开始扫描：'+$_.Exception.Message
    }
})
$timer=New-Object Windows.Threading.DispatcherTimer
$timer.Interval=[timespan]::FromMilliseconds(250)
$timer.Add_Tick({
    if(-not $script:scanWorker -or -not $script:scanOperation.IsCompleted){return}
    try {
        $rows=@($script:scanWorker.EndInvoke($script:scanOperation))
        if($script:scanWorker.HadErrors){throw '部分目录无法读取，请检查路径和权限。'}
        $Files.ItemsSource=$rows
        $Status.Text='找到 '+$rows.Count+' 个文件，按大小排序；请勾选要删除的文件。'
    } catch {$Status.Text='扫描未完成：'+$_.Exception.Message}
    finally {
        $script:scanWorker.Dispose();$script:scanWorker=$null;$script:scanOperation=$null
        $Scan.IsEnabled=$true;$Delete.IsEnabled=$true
    }
})
$All.Add_Click({foreach($row in $Files.ItemsSource){if($row.State -ne '已删除'){$row.Selected=$true}};$Files.Items.Refresh()})
$None.Add_Click({foreach($row in $Files.ItemsSource){$row.Selected=$false};$Files.Items.Refresh()})
$Delete.Add_Click({
    [void]$Files.CommitEdit();[void]$Files.CommitEdit()
    $selected=@($Files.ItemsSource | Where-Object { $_.Selected -and $_.State -ne '已删除' })
    if(-not $selected.Count){$Status.Text='请先勾选文件。';return}
    $size=($selected | Measure-Object Bytes -Sum).Sum / 1GB
    $confirm=New-Object Windows.Window
    $confirm.Title='确认永久删除';$confirm.Owner=$window;$confirm.Width=650;$confirm.Height=450;$confirm.WindowStartupLocation='CenterOwner'
    $layout=New-Object Windows.Controls.DockPanel;$layout.Margin='15';$confirm.Content=$layout
    $ok=New-Object Windows.Controls.Button;$ok.Content='确认永久删除';$ok.Padding='12,8';[Windows.Controls.DockPanel]::SetDock($ok,'Bottom');[void]$layout.Children.Add($ok)
    $text=New-Object Windows.Controls.TextBox;$text.IsReadOnly=$true;$text.TextWrapping='Wrap';$text.VerticalScrollBarVisibility='Auto'
    $text.Text=('将永久删除 {0} 个文件，共 {1:N2} G。无法从回收站恢复。请核对完整路径：' -f $selected.Count,$size)+"`r`n`r`n"+($selected.Path -join "`r`n")
    [void]$layout.Children.Add($text);$ok.Add_Click({$confirm.DialogResult=$true})
    if($confirm.ShowDialog() -ne $true){return}
    $done=0;[long]$bytes=0
    foreach($row in $selected){
        try{Remove-ReviewedDownload -Root $downloads -Entry $row;$row.State='已删除';$row.Selected=$false;$done++;$bytes+=$row.Bytes}
        catch{$row.State='未删除：'+$_.Exception.Message}
    }
    $Files.Items.Refresh();$Status.Text=('已删除 {0} 个文件，文件大小合计 {1:N2} G；C 盘实际可用空间以系统显示为准。' -f $done,($bytes/1GB))
})
$Installer.Add_Click({
    [void][Windows.MessageBox]::Show('安装器缓存用于软件修复、升级和卸载，不能仅凭日期判断是否可删。请通过对应软件的卸载或维护功能处理。','安装缓存')
    Start-Process 'ms-settings:appsfeatures'
})
$Defender.Add_Click({
    [void][Windows.MessageBox]::Show('请在 Windows 安全中心的保护历史记录中查看隔离项，并对不再需要的威胁选择删除；不要恢复未知文件。','Defender 隔离项')
    Start-Process 'windowsdefender://history'
})
$window.Add_Closed({$timer.Stop();if($script:scanWorker){$script:scanWorker.Stop();$script:scanWorker.Dispose();$script:scanWorker=$null;$script:scanOperation=$null}})
$timer.Start();[void]$window.ShowDialog()

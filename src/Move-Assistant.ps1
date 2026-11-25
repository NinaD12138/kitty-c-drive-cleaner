param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'App-Paths.ps1')
$paths=Get-AppPaths
$base=$paths.Source
$dataRoot=$paths.Data
if(-not $SelfTest){Initialize-AppData $paths}
. (Join-Path $base 'Storage.ps1')
. (Join-Path $base 'Transfer.ps1')
. (Join-Path $base 'Destinations.ps1')
. (Join-Path $base 'Job-State.ps1')
. (Join-Path $base 'Migration-Model.ps1')
trap {
    $detail=($_ | Out-String)
    if($SelfTest) { Write-Output $detail; exit 1 }
    try { [IO.File]::WriteAllText((Join-Path $dataRoot 'assistant-error.txt'),$detail,(New-Object Text.UTF8Encoding($true))) } catch {}
    [void][Windows.MessageBox]::Show($detail,'迁移助手错误'); break
}
[xml]$markup=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Kitty · 大文件迁移" Width="1080" Height="740" MinWidth="850" MinHeight="600" WindowStartupLocation="CenterScreen" Background="#FFF7FA" FontFamily="Microsoft YaHei UI" FontSize="14">
 <Grid Margin="22"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
  <StackPanel Margin="0,0,0,16"><TextBlock Text="给 C 盘腾点空间" FontSize="26" Foreground="#A33865"/><TextBlock x:Name="DiskStatus" Margin="0,8,0,0"/><Border x:Name="BatchBanner" Visibility="Collapsed" Background="#EAF8EE" CornerRadius="12" Padding="14" Margin="0,12,0,0"><StackPanel><TextBlock x:Name="BatchTitle" FontSize="19" Foreground="#286844"/><TextBlock x:Name="BatchDetails" Margin="0,5,0,0" TextWrapping="Wrap"/><WrapPanel Margin="0,7,0,0"><TextBlock x:Name="BatchDestination" VerticalAlignment="Center" Margin="0,0,14,0"/><Button x:Name="OpenTarget" Content="打开目标文件夹" Padding="12,6"/></WrapPanel></StackPanel></Border></StackPanel>
  <TabControl Grid.Row="1" Background="#FFFAFC">
   <TabItem Header="迁移大文件">
    <Grid Margin="16"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
     <StackPanel Margin="0,0,0,14"><TextBlock Text="1  选择要迁移的大文件" FontSize="22" Foreground="#A33865"/><TextBlock Text="扫描后勾选下方文件，再选择迁移位置。" Margin="0,8,0,0"/><TextBlock Text="扫描 C 盘个人目录中 约 0.05 G 以上的文件，按大小排列。" Margin="0,4,0,0" Foreground="#806978"/></StackPanel>
     <WrapPanel Grid.Row="1" Margin="0,0,0,12"><Button x:Name="ScanFiles" Content="扫描大文件" Padding="16,9" Margin="0,0,12,0"/><Button x:Name="SelectAll" Content="全选" Padding="14,9" Margin="0,0,8,0"/><Button x:Name="SelectNone" Content="取消选择" Padding="14,9"/><TextBlock x:Name="SelectionText" Text="尚未选择文件" Margin="16,0,0,0" VerticalAlignment="Center"/></WrapPanel>
     <DataGrid x:Name="Files" Grid.Row="2" AutoGenerateColumns="False" IsReadOnly="True" SelectionMode="Extended" CanUserAddRows="False" EnableRowVirtualization="True" RowHeight="32" GridLinesVisibility="Horizontal" BorderBrush="#EFCDDA">
      <DataGrid.RowStyle><Style TargetType="DataGridRow"><Style.Triggers><DataTrigger Binding="{Binding CanSelect}" Value="False"><Setter Property="Foreground" Value="#61796A"/><Setter Property="Background" Value="#F2FAF4"/></DataTrigger></Style.Triggers></Style></DataGrid.RowStyle>
      <DataGrid.Columns><DataGridTemplateColumn Header="选择" Width="60"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" IsEnabled="{Binding CanSelect}" HorizontalAlignment="Center" VerticalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn><DataGridTextColumn Header="文件" Binding="{Binding Name}" Width="230" IsReadOnly="True"/><DataGridTextColumn Header="大小 ↓" Binding="{Binding SizeText}" SortMemberPath="Bytes" Width="100" IsReadOnly="True"/><DataGridTextColumn Header="原位置" Binding="{Binding Source}" Width="360" IsReadOnly="True"/><DataGridTextColumn Header="状态" Binding="{Binding State}" Width="170" IsReadOnly="True"/></DataGrid.Columns>
     </DataGrid>
     <WrapPanel Grid.Row="3" Margin="0,16,0,10"><Button x:Name="ChooseAndMove" Content="2  选择其他盘的位置" Padding="20,12" Background="#FFDCEB" Foreground="#8C2854" Margin="0,0,12,0"/><Button x:Name="RevealFile" Content="查看文件位置" Padding="12,12" Margin="0,0,10,0"/><Button x:Name="OpenLogs" Content="迁移记录" Padding="12,12"/></WrapPanel>
     <StackPanel Grid.Row="4"><TextBlock x:Name="FileStatus" Text="先点击扫描大文件。选择位置后，按文件逐项确认迁移。" TextWrapping="Wrap"/><TextBlock Text="自动校验副本后再移除 C 盘原件；同名不覆盖，占用文件不迁移。" TextWrapping="Wrap" Foreground="#806978" Margin="0,7,0,0"/></StackPanel>
    </Grid>
   </TabItem>
   <TabItem Header="更多清理办法"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20">
    <TextBlock Text="这些内容也可以检查" FontSize="23" Foreground="#A33865" Margin="0,0,0,16"/>
    <TextBlock Text="OneDrive：已同步文件可右键选择释放空间，保留云端副本；不要直接删除同步文件。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <TextBlock Text="Windows.old：从系统临时文件清理以前的 Windows 安装；清理后会失去对应版本的回退能力。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <TextBlock Text="微信和游戏数据：使用微信存储管理或游戏平台的游戏库迁移功能；不要直接搬动聊天记录或安装目录。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <TextBlock Text="浏览器与聊天软件缓存：通过软件自身设置清理，保留需要的密码、登录数据和附件。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <TextBlock Text="不用的可选功能、离线地图、语言包：从 Windows 设置中逐项检查。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <TextBlock Text="组件存储：管理员终端先运行 DISM /Online /Cleanup-Image /AnalyzeComponentStore；需要时用 /StartComponentCleanup，不直接删除 WinSxS。" TextWrapping="Wrap" Margin="0,0,0,16"/>
    <WrapPanel><Button x:Name="OpenStorage" Content="打开存储设置" Padding="14,10" Margin="0,0,10,0"/><Button x:Name="OpenFeatures" Content="打开可选功能" Padding="14,10"/></WrapPanel>
   </StackPanel></ScrollViewer></TabItem>
  </TabControl>
 </Grid>
</Window>
'@
$window=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $markup))
foreach($name in @('DiskStatus','ScanFiles','Files','SelectAll','SelectNone','SelectionText','ChooseAndMove','RevealFile','OpenLogs','FileStatus','OpenStorage','OpenFeatures','BatchBanner','BatchTitle','BatchDetails','BatchDestination','OpenTarget')) { Set-Variable -Name $name -Value $window.FindName($name) -Scope Script }
$script:fileJob=$null; $script:moveJob=$null; $script:currentItem=$null; $script:target=$null
$script:queue=New-Object 'System.Collections.Generic.Queue[object]'
$script:batch=$false; $script:success=0; $script:skipped=0; $script:failed=0; [long]$script:bytes=0
$script:migrationLogDir=Join-Path $dataRoot 'migration-logs';$script:migrationHistoryPath=Join-Path $dataRoot 'last-migration.json';$script:lastBatchTarget=$null
function Show-Error($message) { [void][Windows.MessageBox]::Show([string]$message,'未执行 / 操作失败','OK','Warning') }
function Refresh-Disk {
    try { $d=Get-CDriveSnapshot; $DiskStatus.Text='C 盘当前可用 '+(Format-Space $d.FreeBytes)+' / '+(Format-Space $d.TotalBytes) } catch { $DiskStatus.Text='容量暂不可用' }
}
function Set-BatchControls([bool]$enabled) {
    $ScanFiles.IsEnabled=$enabled; $SelectAll.IsEnabled=$enabled; $SelectNone.IsEnabled=$enabled; $ChooseAndMove.IsEnabled=$enabled; $Files.IsEnabled=$enabled
    Refresh-MigrationSelection
}
function Get-SelectedFiles {
    [void]$Files.CommitEdit([Windows.Controls.DataGridEditingUnit]::Cell,$true)
    [void]$Files.CommitEdit([Windows.Controls.DataGridEditingUnit]::Row,$true)
    @($Files.ItemsSource | Where-Object { $_.Selected -and $_.CanSelect })
}
function Finish-Batch {
    $script:batch=$false; Set-BatchControls $true; Refresh-Disk
    $FileStatus.Text="本次完成 $script:success 项，跳过 $script:skipped 项，失败 $script:failed 项；已迁移 $(Format-Space $script:bytes)。"
    try { $after=Get-CDriveSnapshot; $delta=[long]$after.FreeBytes-[long]$script:batchBefore.FreeBytes; $FileStatus.Text+=' C 盘可用空间净变化：'+(Format-Space $delta)+'（受其他程序读写影响）。' } catch {}
    $script:lastBatchTarget=$script:target
    $BatchTitle.Text=if($script:failed -gt 0){'本次迁移已结束，部分文件未完成'}elseif($script:success -gt 0){'迁移已完成'}else{'本次未迁移文件'}
    $BatchDetails.Text=$FileStatus.Text
    $BatchDestination.Text='目标位置：'+$script:lastBatchTarget;$BatchBanner.Visibility='Visible'
    $ScanFiles.Content='继续扫描大文件';$FileStatus.Text=if($script:success -gt 0){'已迁移的文件已取消勾选。可以打开目标文件夹，或继续扫描其他文件。'}else{'本次没有迁移文件，可以重新选择后再试。'}
    Refresh-MigrationSelection
    try{Write-JsonAtomic $script:migrationHistoryPath ([pscustomobject]@{Time=(Get-Date).ToString('o');Target=$script:lastBatchTarget;Success=$script:success;Skipped=$script:skipped;Failed=$script:failed;Bytes=$script:bytes;Details=$BatchDetails.Text;Items=@($Files.ItemsSource | ForEach-Object {[pscustomobject]@{Name=$_.Name;Source=$_.Source;Destination=$_.Destination;Bytes=$_.Bytes;State=$_.State;Selected=$false}})})}catch{$FileStatus.Text+=' 本次结果未能保存，请查看迁移记录。'}
}
function Restore-MigrationHistory {
    try {
        if(Test-Path -LiteralPath $script:migrationHistoryPath) {
            $saved=Get-Content -LiteralPath $script:migrationHistoryPath -Raw | ConvertFrom-Json
            $script:lastBatchTarget=[string]$saved.Target
            Set-MigrationItems @($saved.Items)
            $BatchTitle.Text='最近一次迁移结果';$BatchDetails.Text=[string]$saved.Details
        } else {
            $records=@(Get-ChildItem -LiteralPath $script:migrationLogDir -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 50 | ForEach-Object {try{$r=Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json;if($r.Status -eq '已校验并迁移' -and $r.Source -and $r.Destination){$r}}catch{}})
            if(-not $records.Count){return}
            $script:lastBatchTarget=[IO.Path]::GetDirectoryName([string]$records[0].Destination)
            [long]$bytes=0
            $items=@(foreach($record in $records){$bytes+=[long]$record.Bytes;[pscustomobject]@{Name=[IO.Path]::GetFileName([string]$record.Source);Source=$record.Source;Destination=$record.Destination;Bytes=$record.Bytes;State='已迁移并校验（历史记录）';Selected=$false}})
            Set-MigrationItems @($items | Sort-Object Bytes -Descending)
            $BatchTitle.Text='最近保存的迁移记录';$BatchDetails.Text="最近 $($records.Count) 条成功记录，共 $(Format-Space $bytes)。以下为历史记录，不会再次迁移。"
        }
        $BatchDestination.Text='最近目标：'+$script:lastBatchTarget;$BatchBanner.Visibility='Visible'
        $ScanFiles.Content='继续扫描大文件';$FileStatus.Text='已完成的文件不可重复勾选。可打开目标文件夹，或继续扫描新的文件。'
        Refresh-MigrationSelection
    } catch {$FileStatus.Text='历史记录暂时无法读取，仍可扫描新文件。'}
}
function Start-NextMigration {
    while($script:queue.Count -gt 0) {
        $item=$script:queue.Dequeue(); $script:currentItem=$item
        try { $paths=Assert-MigrationPaths $item.Source $script:target } catch {
            $script:failed++; $item.State='未执行：'+$_.Exception.Message; Show-Error $_.Exception.Message; continue
        }
        $answer=[Windows.MessageBox]::Show("文件：$($item.Name)`n大小：$(Format-Space $paths.Bytes)`n`n原位置：$($paths.Source)`n目标位置：$($paths.Destination)`n`n确认迁移此文件？副本校验成功后移除原件，不进入回收站；旧路径引用可能失效。`n选择 否 跳过此项，选择 取消 结束本次剩余迁移。",'确认迁移','YesNoCancel','Question')
        if($answer -eq 'Cancel') { $script:skipped+=$script:queue.Count+1; $script:queue.Clear(); Finish-Batch; return }
        if($answer -ne 'Yes') { $script:skipped++; $item.State='已跳过'; continue }
        $item.State='正在复制与校验'
        $FileStatus.Text='正在迁移：'+$item.Name+'。请等待校验完成。'
        try { $script:moveJob=Start-Job -ArgumentList $base,$paths.Source,$script:target -ScriptBlock { param($root,$src,$target); . (Join-Path $root 'Transfer.ps1'); Invoke-VerifiedMigration $src $target }; return }
        catch { $script:failed++; $item.State='无法启动迁移'; Show-Error $_.Exception.Message }
    }
    Finish-Batch
}
$ScanFiles.Add_Click({
    if($script:fileJob -or $script:batch) { return }
    $ScanFiles.IsEnabled=$false; $FileStatus.Text='正在扫描大文件，找到后会显示在下方列表…'
    $script:fileJob=Start-Job -ArgumentList $base -ScriptBlock { param($root); . (Join-Path $root 'Storage.ps1'); . (Join-Path $root 'Inventory.ps1'); Get-MigrationCandidates $root }
    Refresh-MigrationSelection
})
$SelectAll.Add_Click({ foreach($item in $Files.ItemsSource) { if($item.CanSelect) { $item.Selected=$true } }; Refresh-MigrationSelection })
$SelectNone.Add_Click({ foreach($item in $Files.ItemsSource) { $item.Selected=$false }; Refresh-MigrationSelection })
$ChooseAndMove.Add_Click({
    $items=@(Get-SelectedFiles)
    if(-not $items.Count) { Refresh-MigrationSelection; if($BatchBanner.Visibility -ne 'Visible'){$FileStatus.Text='请先勾选要迁移的文件，再选择其他盘的位置。'};return }
    $target=Show-TargetPicker
    if(-not $target) { $FileStatus.Text='已取消选择位置，文件未改动。'; return }
    $script:target=$target; $script:queue.Clear(); foreach($item in $items) { $script:queue.Enqueue($item) }
    $script:batchBefore=Get-CDriveSnapshot
    $script:success=0; $script:skipped=0; $script:failed=0; $script:bytes=0; $script:batch=$true
    $BatchBanner.Visibility='Collapsed'
    Set-BatchControls $false; Start-NextMigration
})
$RevealFile.Add_Click({
    $item=$Files.SelectedItem; if(-not $item) { return }
    $path=if(-not $item.CanSelect -and $item.Destination){$item.Destination}else{$item.Source}
    try { Start-Process explorer.exe -ArgumentList ('/select,"'+$path+'"') | Out-Null } catch { Show-Error $_.Exception.Message }
})
$OpenLogs.Add_Click({ try { $dir=$script:migrationLogDir; [void][IO.Directory]::CreateDirectory($dir); Start-Process explorer.exe -ArgumentList ('"'+$dir+'"') | Out-Null } catch { Show-Error $_.Exception.Message } })
$OpenTarget.Add_Click({if($script:lastBatchTarget){try{if(-not(Test-Path -LiteralPath $script:lastBatchTarget -PathType Container)){throw '目标文件夹当前不可访问。'};Start-Process explorer.exe -ArgumentList ('"'+$script:lastBatchTarget+'"') | Out-Null}catch{Show-Error $_.Exception.Message}}})
$OpenStorage.Add_Click({ Start-Process 'ms-settings:storagesense' | Out-Null })
$OpenFeatures.Add_Click({ Start-Process 'ms-settings:optionalfeatures' | Out-Null })
$timer=New-Object Windows.Threading.DispatcherTimer; $timer.Interval=[timespan]::FromMilliseconds(500)
$timer.Add_Tick({
    Refresh-MigrationSelection
    if($script:fileJob -and $script:fileJob.State -in @('Completed','Failed','Stopped')) {
        try {
            $output=@(Receive-Job $script:fileJob -ErrorAction Stop)
            if($script:fileJob.State -ne 'Completed') { throw '扫描未完成，请重试。' }
            $result=$output[0]; Set-MigrationItems @($result.Items)
            $limited=if($result.Limited) { '本次达到扫描限制，结果可能不完整。' } else { '' }
            $FileStatus.Text="找到 $(@($result.Items).Count) 个文件。请勾选文件，再点击 2 选择其他盘的位置。$limited"
        } catch { $FileStatus.Text='扫描失败：'+$_.Exception.Message }
        Remove-Job $script:fileJob -Force; $script:fileJob=$null; $ScanFiles.IsEnabled=$true;$ScanFiles.Content='重新扫描大文件';Refresh-MigrationSelection
    }
    if($script:moveJob -and $script:moveJob.State -in @('Completed','Failed','Stopped')) {
        try {
            $output=@(Receive-Job $script:moveJob -ErrorAction Stop)
            if($script:moveJob.State -ne 'Completed' -or -not $output.Count) { throw '迁移未完成，请核对两端文件。' }
            $result=$output[0]
            if(-not $result.Destination -or $result.Status -ne '已校验并迁移' -or $result.Source -ne $script:currentItem.Source){throw '没有收到与当前文件一致的迁移成功结果，请核对两端文件。'}
            $script:success++; $script:bytes+=$result.Bytes
            $script:currentItem.Destination=[string]$result.Destination;$script:currentItem.State='已迁移并校验'; $script:currentItem.Selected=$false
            try { $dir=$script:migrationLogDir; [void][IO.Directory]::CreateDirectory($dir); $log=Join-Path $dir ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)+'.json'); [IO.File]::WriteAllText($log,($result | ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($true))) } catch { Show-Error '文件已迁移成功，但无法保存迁移记录。' }
        } catch { $script:failed++; $script:currentItem.State='失败，请核对'; Show-Error $_.Exception.Message }
        Refresh-MigrationSelection; Remove-Job $script:moveJob -Force; $script:moveJob=$null; Refresh-Disk
        Start-NextMigration
    }
})
$window.Add_Closing({
    if($script:batch -or $script:moveJob) { $_.Cancel=$true; Show-Error '请等待当前文件复制与校验结束。后续确认时选择取消即可停止剩余迁移。'; return }
    if($script:fileJob) { Stop-Job $script:fileJob; Remove-Job $script:fileJob -Force }
    $timer.Stop()
})
Refresh-Disk
Refresh-MigrationSelection
if($SelfTest) {
    $window.Show(); $window.UpdateLayout()
    if($window.Title -match '软件' -or $Files.Columns[0] -isnot [Windows.Controls.DataGridTemplateColumn]) { throw 'Migration-only UI or selection missing' }
    [void](Show-TargetPicker -SelfTest)
    $window.Close(); 'PASS: migration-only interface, checkbox selection and non-C destination picker.'; return
}
$timer.Start()
Restore-MigrationHistory
[void]$window.ShowDialog()

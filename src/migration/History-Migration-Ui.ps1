param(
    [ValidateSet('Codex','ClaudeCode')][string]$Provider = 'Codex',
    [switch]$SelfTest
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
. (Join-Path $PSScriptRoot 'History-Migration.ps1')
. (Join-Path $PSScriptRoot '..\Common.ps1')

[xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Kitty · 历史迁移" Width="560" SizeToContent="Height"
        WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Background="#FFF7FA" FontFamily="Microsoft YaHei UI" FontSize="14">
  <StackPanel Margin="24">
    <TextBlock x:Name="Heading" FontSize="22" Foreground="#A33865" Margin="0,0,0,12"/>
    <TextBlock x:Name="Paths" Foreground="#65535E" TextWrapping="Wrap" Margin="0,0,0,14"/>
    <TextBlock x:Name="Guide" TextWrapping="Wrap" Foreground="#65535E" Margin="0,0,0,14" Visibility="Collapsed"/>
    <TextBlock x:Name="Status" TextWrapping="Wrap" Margin="0,0,0,16" AutomationProperties.LiveSetting="Polite"/>
    <ProgressBar x:Name="Progress" Height="5" IsIndeterminate="True" Visibility="Collapsed" Margin="0,0,0,12"/>
    <WrapPanel>
      <Button x:Name="Migrate" Padding="14,8" Margin="0,0,8,0" Background="#FFDCEB" Foreground="#8C2854"/>
      <Button x:Name="Release" Content="释放 C 盘副本" Padding="14,8" Margin="0,0,8,0" Background="#FFDCEB" Foreground="#8C2854"/>
      <Button x:Name="Refresh" Content="刷新状态" Padding="14,8" Margin="0,0,8,0"/>
      <Button x:Name="Close" Content="关闭" Padding="14,8" IsCancel="True"/>
    </WrapPanel>
  </StackPanel>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($markup))
$label = if ($Provider -eq 'Codex') { 'Codex' } else { 'Claude Code' }
$window.Title = "Kitty · $label 历史迁移"
$window.FindName('Heading').Text = "$label 历史迁移"
if ($Provider -eq 'ClaudeCode') {
    $guide = $window.FindName('Guide')
    $guide.Text = '迁移本机 Claude Code 会话。Claude 桌面版的账号聊天可在「设置 → 隐私」导出。Cowork 本地数据请用 Claude 自带的导出或存储管理功能。'
    $guide.Visibility = 'Visible'
}
$paths = $window.FindName('Paths')
$status = $window.FindName('Status')
$progress = $window.FindName('Progress')
$migrate = $window.FindName('Migrate')
$release = $window.FindName('Release')
$refresh = $window.FindName('Refresh')
$script:job = $null
$script:plan = $null
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(300)

function Show-HistoryStatus {
    $migrate.Visibility = 'Collapsed'
    $release.Visibility = 'Collapsed'
    try {
        $script:plan = New-HistoryMigrationPlan -Provider $Provider
        $paths.Text = @($script:plan.Source, $script:plan.Target) -join [Environment]::NewLine
        switch (Get-HistoryMigrationState $script:plan) {
            'Local' {
                $status.Text = "先退出 $label。KittyCleaner 会复制并校验历史，再将旧路径连接到 D 盘。"
                $migrate.Content = '复制并迁移到 D 盘'
                $migrate.Visibility = 'Visible'
            }
            'LinkMissing' {
                $status.Text = 'Codex 已在使用 D 盘数据。恢复旧路径，可让仍引用 C 盘地址的聊天访问 D 盘内容。'
                $migrate.Content = '恢复旧路径'
                $migrate.Visibility = 'Visible'
            }
            'Interrupted' {
                $status.Text = "检测到上次迁移中断。退出 $label 后可以继续完成旧路径连接。"
                $migrate.Content = '继续上次迁移'
                $migrate.Visibility = 'Visible'
            }
            'PendingRelease' {
                $status.Text = "请重新打开 $label，确认旧会话和正文可用，再回来释放 C 盘副本。"
                $release.Visibility = 'Visible'
            }
            'Migrated' { $status.Text = '历史位于 D 盘，旧路径可访问。没有待释放的 C 盘副本。' }
            'Absent' { $status.Text = "未找到 $label 历史目录。" }
        }
    } catch {
        $status.Text = $_.Exception.Message
    }
}

function Start-HistoryAction([string]$action) {
    try {
        $module = Join-Path $PSScriptRoot 'History-Migration.ps1'
        $script:job = Start-Job -ArgumentList @($module, $script:plan, $action) -ScriptBlock {
            param($modulePath, $plan, $action)
            . $modulePath
            Invoke-HistoryMigrationAction -Plan $plan -Action $action
        }
        $status.Text = if ($action -eq 'Migrate') { "正在处理并校验 $label 历史，请保持它关闭。" } else { '正在验证 D 盘历史并释放 C 盘副本。' }
        $progress.Visibility = 'Visible'
        $migrate.IsEnabled = $false
        $release.IsEnabled = $false
        $refresh.IsEnabled = $false
        $timer.Start()
    } catch {
        $status.Text = $_.Exception.Message
    }
}

$migrate.Add_Click({ Start-HistoryAction 'Migrate' })
$release.Add_Click({
    $choice = [Windows.MessageBox]::Show(
        $window, '你已确认旧聊天可打开吗？继续将永久删除迁移时保留的 C 盘副本。',
        '释放 C 盘副本', 'YesNo', 'Warning', 'No'
    )
    if ($choice -eq 'Yes') { Start-HistoryAction 'Release' }
})
$refresh.Add_Click({ Show-HistoryStatus })
$window.Add_Closing({ if ($script:job) { $_.Cancel = $true } })
$timer.Add_Tick({
    if ($script:job.State -in @('NotStarted','Running')) { return }
    $timer.Stop()
    try {
        $result = Receive-Job -Job $script:job -ErrorAction Stop
        Show-HistoryStatus
        if ($null -ne $result.ReleasedBytes) {
            $status.Text += ' 已移除约 ' + (Format-Space $result.ReleasedBytes) + ' 的 C 盘副本文件。'
        }
    } catch {
        Show-HistoryStatus
        $status.Text = $_.Exception.Message
    } finally {
        Remove-Job -Job $script:job -Force
        $script:job = $null
        $progress.Visibility = 'Collapsed'
        $migrate.IsEnabled = $true
        $release.IsEnabled = $true
        $refresh.IsEnabled = $true
    }
})

Show-HistoryStatus
if ($SelfTest) { $status.Text; return }
[void]$window.ShowDialog()

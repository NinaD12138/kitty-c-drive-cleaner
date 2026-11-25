param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
. (Join-Path $PSScriptRoot 'App-Paths.ps1')
$paths = Get-AppPaths
$base = $paths.Source
$assetRoot = $paths.Assets
$dataRoot = $paths.Data
. (Join-Path $base 'Storage.ps1')
. (Join-Path $base 'Progress.ps1')
if ($SelfTest) {
    foreach ($file in @(Get-ChildItem -LiteralPath $base -Filter '*.ps1' -File)) {
        $tokens = $null
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
        if ($errors.Count) {
            throw ($errors | Out-String)
        }
    }
    foreach ($name in @('idle.mp4', 'action.mp4')) {
        if (-not (Test-Path -LiteralPath (Join-Path $assetRoot $name))) {
            throw "Missing $name" 
        } 
    }
    foreach ($name in @('mountain', 'water-room', 'gym', 'hiker-atlas', 'water-atlas', 'pilates-atlas')) {
        if (-not(Test-Path -LiteralPath (Join-Path $assetRoot ('reminders\' + $name + '.png')))) {
            throw "Missing reminder asset $name"
        }
    }
    'PASS: syntax and video assets. No cleanup performed.'
    return
}
Initialize-AppData $paths
$script:desktopMutex = New-Object Threading.Mutex($false, 'Local\KittyCleanerDesktopV6')
try {
    $script:desktopOwns = $script:desktopMutex.WaitOne(0)
} catch [Threading.AbandonedMutexException] {
    $script:desktopOwns = $true
}
if (-not $script:desktopOwns) {
    [void][Windows.MessageBox]::Show('桌宠已经在运行，请使用已有的桌宠。')
    $script:desktopMutex.Dispose()
    return
}
[xml]$xml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Kitty Cleaner 7" Width="290" Height="363" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize" Topmost="True">
 <Border Background="#FFF6F9" CornerRadius="18" Padding="8" BorderBrush="#F5A8C5" BorderThickness="1">
  <Grid><Grid.RowDefinitions><RowDefinition Height="62"/><RowDefinition Height="*"/><RowDefinition Height="20"/></Grid.RowDefinitions>
   <TextBlock x:Name="Status" Text="单击清理 · 双击更多" TextWrapping="Wrap" TextAlignment="Center" Foreground="#A33865" VerticalAlignment="Center" HorizontalAlignment="Center"/>
   <Grid Grid.Row="1" x:Name="Surface" Background="Transparent"><MediaElement x:Name="Idle" LoadedBehavior="Manual" UnloadedBehavior="Manual" Stretch="UniformToFill" IsMuted="True" IsHitTestVisible="False"/><MediaElement x:Name="Action" LoadedBehavior="Manual" UnloadedBehavior="Manual" Stretch="UniformToFill" IsMuted="True" Visibility="Collapsed" IsHitTestVisible="False"/></Grid>
   <TextBlock Grid.Row="2" Text="拖动移动位置 · 右键退出" FontSize="10" Foreground="#AA758B" HorizontalAlignment="Center" VerticalAlignment="Center"/>
  </Grid>
 </Border>
</Window>
'@
$pet = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xml))
$idle = $pet.FindName('Idle')
$action = $pet.FindName('Action')
$surface = $pet.FindName('Surface')
$status = $pet.FindName('Status')
$idle.Source = [uri](Join-Path $assetRoot 'idle.mp4')
$action.Source = [uri](Join-Path $assetRoot 'action.mp4')
$pet.Left = [Math]::Max(0, [Windows.SystemParameters]::WorkArea.Right - 320)
$pet.Top = [Math]::Max(0, [Windows.SystemParameters]::WorkArea.Bottom - 365)
$script:busy = $false
$script:acting = $false
$script:process = $null
$script:panel = $null
$script:report = $null
$lastReport = Get-ChildItem -LiteralPath (Join-Path $dataRoot 'logs') -Filter 'cleanup-*.txt' -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match '^cleanup-[^.]+\.txt$' 
} | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($lastReport) {
    $script:report = $lastReport.FullName 
}
function Get-SpaceDisplay {
    try {
        $now = Get-CDriveSnapshot
        $text = "当前 C 盘可用：$(Format-Space $now.FreeBytes) / $(Format-Space $now.TotalBytes)`n"
        $ready = Get-DeepCleanupReadiness $now
        if (-not $ready.Allowed) {
            $text += '当前暂停深度清理：需先保留 ' + (Format-Space $ready.MinimumBytes) + " 可用空间。`n"
        }
        if ($script:busy) {
            return $text + (Format-CleanupProgress (Read-CleanupProgress $script:report)) 
        }
        if ($script:report -and (Test-Path -LiteralPath ($script:report + '.summary.json'))) {
            $data = Get-Content -LiteralPath ($script:report + '.summary.json') -Raw | ConvertFrom-Json
            $failures = @(Get-CleanupFailureMessages $data $script:report)
            if ($failures.Count) {
                $data | Add-Member -NotePropertyName ErrorMessages -NotePropertyValue $failures -Force
            }
            return $text + "`n最近一次清理统计`n" + (Format-CleanupSummary $data)
        }
        return $text + '本次暂无清理统计。'
    } catch {
        return '容量统计暂不可用：' + $_.Exception.Message 
    }
}
function Refresh-Results {
    if ($script:spaceBox) {
        $script:spaceBox.Text = Get-SpaceDisplay 
    }
    if ($script:resultBox -and $script:report -and (Test-Path -LiteralPath $script:report)) {
        $script:resultBox.Text = [IO.File]::ReadAllText($script:report) 
    }
}
$settingsFile = Join-Path $dataRoot 'preferences.json'
$script:armed = $false
try {
    $script:armed = [bool]((Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json).automaticCleanup) 
} catch {
}
function Save-Preferences {
    @{
        automaticCleanup = $script:armed
    } | ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8 
}
function Open-Tool($uri) {
    try {
        Start-Process $uri | Out-Null 
    } catch {
        [void][Windows.MessageBox]::Show($_.Exception.Message) 
    } 
}
function Restore-Idle {
    $action.Stop()
    $action.Visibility = 'Collapsed'
    $idle.Visibility = 'Visible'
    $idle.Position = [timespan]::Zero
    $idle.Play()
    $script:acting = $false
}
$idle.Add_MediaEnded({
        $idle.Position = [timespan]::Zero; $idle.Play() 
    })
$action.Add_MediaEnded({
        Restore-Idle 
    })
. (Join-Path $base 'Cleanup-Ui.ps1')
. (Join-Path $base 'Reminders.ps1')
$script:watch = New-Object Windows.Threading.DispatcherTimer
$script:watch.Interval = [timespan]::FromMilliseconds(500)
$script:watch.Add_Tick({
        if (-not $script:busy -and $script:pendingDeep -and -not $script:activeReminder) {
            $next = $script:pendingDeep; $script:pendingDeep = $null
            Ask-DeepCleanup $next
        } else {
            Update-CleanupJob 
        }
        if ($script:acting -and (Get-Date) -gt $script:animationDeadline) {
            Restore-Idle 
        }
    })
$script:watch.Start()
function Show-Options {
    if ($script:panel -and $script:panel.IsVisible) {
        Refresh-Results
        [void]$script:panel.Activate()
        return 
    }
    $w = New-Object Windows.Window
    $script:panel = $w
    $w.Title = 'Kitty · 更多操作'
    $w.Width = 520
    $w.Height = 650
    $w.Background = '#FFF5FA'
    $w.FontFamily = 'Microsoft YaHei UI'
    $w.WindowStartupLocation = 'CenterScreen'
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $w.Content = $scroll
    $stack = New-Object Windows.Controls.StackPanel
    $stack.Margin = '22'
    $scroll.Content = $stack
    $heading = New-Object Windows.Controls.TextBlock
    $heading.Text = '选择你要做的事'
    $heading.FontSize = 24
    $heading.Margin = '0,0,0,18'
    [void]$stack.Children.Add($heading)
    $script:spaceBox = New-Object Windows.Controls.TextBlock
    $script:spaceBox.FontSize = 16
    $script:spaceBox.Foreground = '#A33865'
    $script:spaceBox.TextWrapping = 'Wrap'
    $script:spaceBox.Margin = '0,0,0,18'
    $script:spaceBox.Text = Get-SpaceDisplay
    [void]$stack.Children.Add($script:spaceBox)
    function Add-Button($title, [scriptblock]$handler) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $title
        $b.Padding = '12'
        $b.Margin = '0,0,0,10'
        $b.Background = '#FFE0EC'
        $b.Add_Click($handler)
        [void]$stack.Children.Add($b) 
    }
    Add-Button '我的提醒 · 时间、次数与动画' {
        Show-ReminderSettings 
    }
    Add-Button '迁移大文件 / 更多清理办法' {
        try {
            Start-Process (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "' + (Join-Path $base 'Move-Assistant.ps1') + '"') -WindowStyle Hidden | Out-Null 
        } catch {
            [void][Windows.MessageBox]::Show($_.Exception.Message) 
        }
    }
    Add-Button '深度清理旧系统组件' {
        Ask-DeepCleanup $null 
    }
    Add-Button '全盘恶意软件扫描（较慢，单独运行）' {
        try {
            Start-Process (Join-Path $env:WINDIR 'System32\MRT.exe') -ArgumentList '/F:Y' -Verb RunAs | Out-Null 
        } catch {
            [void][Windows.MessageBox]::Show($_.Exception.Message) 
        } 
    }
    Add-Button '第 8 步 · 更改新内容保存位置' {
        Open-Tool 'ms-settings:savelocations' 
    }
    Add-Button '第 9 步 · 微信缓存清理与迁移指引' {
        [void][Windows.MessageBox]::Show("打开微信 → 设置 → 存储空间 / 文件管理。`n选择内置缓存清理，或迁移保存位置。`n先备份聊天记录；不要整目录删除 FileStorage，它包含图片、视频和附件。", '微信清理') 
    }
    Add-Button '打开 Windows 存储感知设置' {
        Open-Tool 'ms-settings:storagepolicies' 
    }
    Add-Button '关闭单击自动清理（下次点击重新确认）' {
        $script:armed = $false
        Save-Preferences
        $status.Text = '已关闭自动清理'
        [void][Windows.MessageBox]::Show('已关闭。下次单击会先询问是否开启。') 
    }
    $note = New-Object Windows.Controls.TextBlock
    $note.Text = '基础清理与深度清理分别统计。各步骤运行期间的提示不代表全流程完成；全部步骤结束后才显示本次结果。'
    $note.TextWrapping = 'Wrap'
    $note.Margin = '0,8,0,12'
    [void]$stack.Children.Add($note)
    $script:resultBox = New-Object Windows.Controls.TextBox
    $script:resultBox.IsReadOnly = $true
    $script:resultBox.TextWrapping = 'Wrap'
    $script:resultBox.MinHeight = 160
    $script:resultBox.Text = '暂无清理记录。'
    [void]$stack.Children.Add($script:resultBox)
    if ($script:report -and (Test-Path -LiteralPath $script:report)) {
        $script:resultBox.Text = [IO.File]::ReadAllText($script:report) 
    }
    $w.Show()
}
$clickTimer = New-Object Windows.Threading.DispatcherTimer
$clickTimer.Interval = [timespan]::FromMilliseconds([Windows.Forms.SystemInformation]::DoubleClickTime + 80)
$clickTimer.Add_Tick({
        $clickTimer.Stop(); Start-Cleanup 
    })
$pet.Add_MouseLeftButtonDown({
        $script:inputReminder = [bool]$script:activeReminder
        $script:down = [Windows.Input.Mouse]::GetPosition($pet); $script:dragged = $false
        if ($_.ClickCount -ge 2) {
            $clickTimer.Stop(); $script:double = $true; Show-Options 
        } else {
            $script:double = $false 
        }
    })
$pet.Add_MouseMove({
        if ([Windows.Input.Mouse]::LeftButton -eq 'Pressed' -and $script:down) {
            $p = [Windows.Input.Mouse]::GetPosition($pet)
            if ([Math]::Abs($p.X - $script:down.X) + [Math]::Abs($p.Y - $script:down.Y) -gt 6) {
                $clickTimer.Stop(); $script:dragged = $true; $pet.DragMove(); $script:down = $null 
            }
        }
    })
$pet.Add_MouseLeftButtonUp({
        if (-not $script:dragged -and -not $script:double -and -not $script:inputReminder -and -not $script:activeReminder) {
            $clickTimer.Stop(); $clickTimer.Start() 
        }; $script:down = $null 
    })
$menu = New-Object Windows.Controls.ContextMenu
$more = New-Object Windows.Controls.MenuItem
$more.Header = '更多操作 / 查看结果'
$more.Add_Click({
        $clickTimer.Stop(); Show-Options 
    })
[void]$menu.Items.Add($more)
$remindersItem = New-Object Windows.Controls.MenuItem
$remindersItem.Header = '我的提醒 · 时间与动画'
$remindersItem.Add_Click({
        $clickTimer.Stop(); Show-ReminderSettings
    })
[void]$menu.Items.Add($remindersItem)
$pauseItem = New-Object Windows.Controls.MenuItem
$pauseItem.Header = '暂停提醒 1 小时'
$pauseItem.Add_Click({
        Pause-Reminders
    })
[void]$menu.Items.Add($pauseItem)
$resumeItem = New-Object Windows.Controls.MenuItem
$resumeItem.Header = '恢复提醒'
$resumeItem.Add_Click({
        Resume-Reminders
    })
[void]$menu.Items.Add($resumeItem)
$exit = New-Object Windows.Controls.MenuItem
$exit.Header = '退出桌宠'
$exit.Add_Click({
        $pet.Close() 
    })
[void]$menu.Items.Add($exit)
$pet.ContextMenu = $menu
$mediaError = {
    $status.Text = '视频播放失败'
    [void][Windows.MessageBox]::Show(('视频解码失败，请确认 Windows 已安装媒体功能。错误：' + $_.ErrorException.Message), '视频播放错误') 
}
$idle.Add_MediaFailed($mediaError)
$action.Add_MediaFailed($mediaError)
$pet.Add_Loaded({
        $idle.Play(); if (-not(Test-Path -LiteralPath $script:reminderConfigPath)) {
            Save-ReminderConfig
        }; $script:reminderSchedulerTimer.Start(); Save-ReminderState 
    })
$pet.Add_Closed({
        $clickTimer.Stop(); $script:reminderSchedulerTimer.Stop(); $script:reminderFrameTimer.Stop(); if ($script:activeReminder) {
            Stop-ReminderAnimation 'Skipped'
        }; if ($script:reminderSettingsWindow) {
            $script:reminderSettingsWindow.Close()
        }; Save-ReminderState; $script:watch.Stop(); $idle.Close(); $action.Close(); if ($script:panel) {
            $script:panel.Close()
        }; if ($script:desktopOwns) {
            $script:desktopMutex.ReleaseMutex(); $script:desktopOwns = $false
        }; $script:desktopMutex.Dispose() 
    })
[void]$pet.ShowDialog()

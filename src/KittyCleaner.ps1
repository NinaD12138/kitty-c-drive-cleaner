param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
. (Join-Path $PSScriptRoot 'Common.ps1')
$paths = Get-AppPaths
$base = $paths.Source
$assetRoot = $paths.Assets
$dataRoot = $paths.Data
$actionClipNames = @(
    'clips\car-window.mp4'
    'clips\hammer-smash.mp4'
    'clips\cleanup-explosion.mp4'
    'clips\office-smash.mp4'
    'clips\office-shatter-fixed-character.mp4'
    'clips\office-shatter-motion-reference.mp4'
    'clips\volcano-eruption.mp4'
    'clips\volcano-violent-eruption.mp4'
    'clips\kitty-idle-blink.mp4'
    'clips\kitty-sipping.mp4'
    'clips\kitty-sipping-blink.mp4'
    'clips\office-fire-sipping.mp4'
    'clips\flying-kicks-original-frame.mp4'
)
if ($SelfTest) {
    foreach ($file in @(Get-ChildItem -LiteralPath $base -Filter '*.ps1' -File -Recurse)) {
        $tokens = $null
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
        if ($errors.Count) {
            throw ($errors | Out-String)
        }
    }
    foreach ($name in (@('idle.mp4') + $actionClipNames)) {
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
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Kitty Cleaner 7.1" Width="290" Height="290" MinWidth="150" MinHeight="150" MaxWidth="800" MaxHeight="800" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize" Topmost="True">
 <Grid Background="Transparent">
  <Grid x:Name="Surface" Background="Transparent" ClipToBounds="True">
   <MediaElement x:Name="Idle" LoadedBehavior="Manual" UnloadedBehavior="Manual" Stretch="UniformToFill" IsMuted="True" IsHitTestVisible="False"/>
   <MediaElement x:Name="Action" LoadedBehavior="Manual" UnloadedBehavior="Manual" Stretch="UniformToFill" IsMuted="True" Visibility="Collapsed" IsHitTestVisible="False"/>
  </Grid>
  <TextBlock x:Name="Status" Visibility="Collapsed"/>
  <Thumb x:Name="ResizeNW" Tag="NW" Width="14" Height="14" HorizontalAlignment="Left" VerticalAlignment="Top" Cursor="SizeNWSE"><Thumb.Template><ControlTemplate><Border Background="Transparent"/></ControlTemplate></Thumb.Template></Thumb>
  <Thumb x:Name="ResizeNE" Tag="NE" Width="14" Height="14" HorizontalAlignment="Right" VerticalAlignment="Top" Cursor="SizeNESW"><Thumb.Template><ControlTemplate><Border Background="Transparent"/></ControlTemplate></Thumb.Template></Thumb>
  <Thumb x:Name="ResizeSW" Tag="SW" Width="14" Height="14" HorizontalAlignment="Left" VerticalAlignment="Bottom" Cursor="SizeNESW"><Thumb.Template><ControlTemplate><Border Background="Transparent"/></ControlTemplate></Thumb.Template></Thumb>
  <Thumb x:Name="ResizeSE" Tag="SE" Width="14" Height="14" HorizontalAlignment="Right" VerticalAlignment="Bottom" Cursor="SizeNWSE"><Thumb.Template><ControlTemplate><Border Background="Transparent"/></ControlTemplate></Thumb.Template></Thumb>
 </Grid>
</Window>
'@
$pet = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xml))
$idle = $pet.FindName('Idle')
$action = $pet.FindName('Action')
$surface = $pet.FindName('Surface')
# Clip the shared surface so videos and reminder scenes have the same rounded outline.
$surface.Add_SizeChanged({ param($sender, $event)
    $radius = [Math]::Min($sender.ActualWidth, $sender.ActualHeight) * 0.08
    $bounds = New-Object Windows.Rect(0, 0, $sender.ActualWidth, $sender.ActualHeight)
    $sender.Clip = New-Object Windows.Media.RectangleGeometry($bounds, $radius, $radius)
})

$status = $pet.FindName('Status')
$idle.Source = [uri](Join-Path $assetRoot 'idle.mp4')
$script:actionClips = @($actionClipNames | ForEach-Object { Join-Path $assetRoot $_ })
$script:remainingActionClips = @()
$script:recentActionClips = @()
$pet.Left = [Math]::Max(0, [Windows.SystemParameters]::WorkArea.Right - 320)
$pet.Top = [Math]::Max(0, [Windows.SystemParameters]::WorkArea.Bottom - 365)
$script:busy = $false
$script:acting = $false
$script:process = $null
$script:panel = $null
$script:report = $null
$script:lastCleanupResult = ''
$script:logsNeedCleanup = $true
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
        if ($script:lastCleanupResult) {
            return $text + "`n本次清理统计`n" + $script:lastCleanupResult
        }
        return $text + '本次暂无清理统计。'
    } catch {
        return '容量统计暂不可用：' + $_.Exception.Message 
    }
}
function Refresh-Results {
    if ($script:spaceBox) {
        $display = Get-SpaceDisplay
        $script:spaceBox.Text = if ($script:busy) { $display } else { ($display -split "`r?`n")[0] } 
    }
    if ($script:resultBox) {
        $script:resultBox.Text = if ($script:busy) { '正在处理，本次结果将在完成后显示。' }
                               elseif ($script:lastCleanupResult) { $script:lastCleanupResult }
                               else { '暂无清理结果；详细日志用完自动删除。' }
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
function Open-ToolWindow([string]$scriptPath, [string]$toolArguments) {
    try {
        $powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + (Join-Path $base $scriptPath) + '"'
        if ($toolArguments) { $arguments += ' ' + $toolArguments }
        Start-Process $powershell -ArgumentList $arguments -WindowStyle Hidden | Out-Null
    } catch {
        [void][Windows.MessageBox]::Show($_.Exception.Message, '工具启动失败')
    }
}

function Start-RandomPetAnimation {
    if ($script:acting -or $script:activeReminder -or $script:promptOpen -or $script:resizing) { return }

    if ($script:remainingActionClips.Count -eq 0) {
        $script:remainingActionClips = @($script:actionClips)
    }
    $available = @($script:remainingActionClips | Where-Object { $_ -notin $script:recentActionClips })
    $clip = Get-Random -InputObject $available
    $script:remainingActionClips = @($script:remainingActionClips | Where-Object { $_ -ne $clip })
    $script:recentActionClips = @(($script:recentActionClips + $clip) | Select-Object -Last 4)
    Start-PetAnimation $clip -PreserveFrame
}

function Start-PetAnimation([string]$clip, [switch]$PreserveFrame) {
    if (-not [IO.File]::Exists($clip)) {
        Show-PetNotice 'Animation' '动画无法播放' '动画文件缺失，请完整解压桌宠文件夹。'
        return
    }
    try {
        $action.Stop()
        $action.Stretch = if ($PreserveFrame) { 'Uniform' } else { 'UniformToFill' }
        $action.Source = [uri]$clip
        $script:acting = $true
        $script:animationDeadline = (Get-Date).AddSeconds(20)
        $idle.Pause()
        $idle.Visibility = 'Collapsed'
        $action.Visibility = 'Visible'
        $action.Position = [timespan]::Zero
        $action.Play()
        $script:watch.Start()
    } catch {
        Restore-Idle
        Show-PetNotice 'Animation' '动画无法播放' $_.Exception.Message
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
$action.Add_MediaOpened({
        if ($script:acting -and $action.NaturalDuration.HasTimeSpan) {
            $script:animationDeadline = (Get-Date).AddSeconds($action.NaturalDuration.TimeSpan.TotalSeconds + 1)
        }
    })
$action.Add_MediaEnded({
        Restore-Idle 
    })
. (Join-Path $base 'Pet-Window.ps1')
Initialize-PetCorners
. (Join-Path $base 'cleanup\Cleanup-Ui.ps1')
. (Join-Path $base 'reminders\Reminders.ps1')
$script:watch = New-Object Windows.Threading.DispatcherTimer
$script:watch.Interval = [timespan]::FromMilliseconds(500)
$script:watch.Add_Tick({
        if (-not $script:busy -and $script:pendingDeep -and -not $script:activeReminder -and -not $script:acting) {
            $next = $script:pendingDeep; $script:pendingDeep = $null
            Ask-DeepCleanup $next
        } else {
            Update-CleanupJob 
        }
        if ($script:busy) { Update-PetNotice 'Cleanup' $status.Text }
        if ($script:logsNeedCleanup -and -not $script:busy) {
            if (Clear-StoredCleanupLogs $paths) {
                $script:logsNeedCleanup = $false
                $script:report = $null
            }
        }
        if ($script:acting -and (Get-Date) -gt $script:animationDeadline) {
            Restore-Idle
        }
        if (-not ($script:busy -or $script:pendingDeep -or $script:acting)) {
            $script:watch.Stop()
        }
    })
function Show-Options {
    if ($script:panel -and $script:panel.IsVisible) {
        Refresh-Results
        [void]$script:panel.Activate()
        return
    }
    $w = New-Object Windows.Window
    $script:panel = $w
    $w.Title = 'Kitty · 设置与清理'
    $w.Width = 570
    $w.Height = 650
    $w.MinWidth = 540
    $w.MinHeight = 600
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
    $heading.Text = '设置与清理'
    $heading.FontSize = 24
    $heading.Foreground = '#8C2854'
    $heading.Margin = '0,0,0,14'
    [void]$stack.Children.Add($heading)
    $capacity = New-Object Windows.Controls.Border
    $capacity.Background = '#FFE8F0'
    $capacity.CornerRadius = '10'
    $capacity.Padding = '14'
    $script:spaceBox = New-Object Windows.Controls.TextBlock
    $script:spaceBox.FontSize = 15
    $script:spaceBox.Foreground = '#A33865'
    $script:spaceBox.TextWrapping = 'Wrap'
    $capacity.Child = $script:spaceBox
    [void]$stack.Children.Add($capacity)
    $tabs = New-Object Windows.Controls.TabControl
    $script:optionsTabs = $tabs
    $tabs.Margin = '0,18,0,14'
    $tabs.Background = '#FFFAFC'
    $tabs.BorderBrush = '#EBCDD9'
    $tabs.FontSize = 14
    [void]$stack.Children.Add($tabs)
    function Add-OptionTab([string]$Title, [string]$Description) {
        $tab = New-Object Windows.Controls.TabItem
        $tab.Header = $Title
        $tab.Padding = '12,9'
        $content = New-Object Windows.Controls.ScrollViewer
        $content.VerticalScrollBarVisibility = 'Auto'
        $content.Height = 310
        $tab.Content = $content
        $panel = New-Object Windows.Controls.StackPanel
        $panel.Margin = '14'
        $content.Content = $panel
        $intro = New-Object Windows.Controls.TextBlock
        $intro.Text = $Description
        $intro.TextWrapping = 'Wrap'
        $intro.Foreground = '#806978'
        $intro.Margin = '0,0,0,12'
        [void]$panel.Children.Add($intro)
        [void]$tabs.Items.Add($tab)
        return $panel
    }
    function Add-OptionButton($Panel, [string]$Title, [scriptblock]$Handler) {
        $button = New-Object Windows.Controls.Button
        $button.Content = $Title
        $button.HorizontalContentAlignment = 'Left'
        $button.Padding = '14,11'
        $button.Margin = '0,0,0,9'
        $button.Background = '#FFE8F0'
        $button.BorderBrush = '#EBCDD9'
        $button.Foreground = '#8C2854'
        $button.Add_Click($Handler)
        [void]$Panel.Children.Add($button)
    }
    $clock = Add-OptionTab '番茄时钟设置' '按自己的节奏安排远眺、喝水、运动和自定义休息提醒。'
    Add-OptionButton $clock '设置提醒时间、次数与休息动画' { Show-ReminderSettings }
    Add-OptionButton $clock '暂停提醒 1 小时' { Pause-Reminders }
    Add-OptionButton $clock '恢复提醒' { Resume-Reminders }
    $deep = Add-OptionTab '深度清理C盘' '自选旧文件、管理安装缓存与隔离项，或清理旧系统组件。'
    Add-OptionButton $deep '自选旧文件 / 安装缓存与隔离项' { Open-ToolWindow 'cleanup\Old-Files-Ui.ps1' }
    Add-OptionButton $deep '清理旧系统组件' { Ask-DeepCleanup $null }
    Add-OptionButton $deep '全盘恶意软件扫描（耗时较长）' {
        try {
            Start-Process (Join-Path $env:WINDIR 'System32\MRT.exe') -ArgumentList '/F:Y' -Verb RunAs | Out-Null
        } catch { [void][Windows.MessageBox]::Show($_.Exception.Message) }
    }
    $storage = Add-OptionTab '存储设置' '让 C 盘保持清醒：迁移大文件、调整保存位置，按需要开启自动清理。'
    Add-OptionButton $storage '迁移大文件 / 存储建议' { Open-ToolWindow 'migration\Move-Assistant.ps1' }
    Add-OptionButton $storage 'Codex 历史迁移到 D 盘' { Open-ToolWindow 'migration\History-Migration-Ui.ps1' '-Provider Codex' }
    Add-OptionButton $storage 'Claude Code 历史迁移到 D 盘' { Open-ToolWindow 'migration\History-Migration-Ui.ps1' '-Provider ClaudeCode' }

    Add-OptionButton $storage '更改新内容保存位置' { Open-Tool 'ms-settings:savelocations' }
    Add-OptionButton $storage '微信缓存清理与迁移指引' {
        [void][Windows.MessageBox]::Show("打开微信 → 设置 → 存储空间 / 文件管理。`n选择内置缓存清理，或迁移保存位置。`n先备份聊天记录；不要整目录删除 FileStorage，它包含图片、视频和附件。", '微信清理')
    }
    Add-OptionButton $storage '设置自动清理（存储感知）' { Open-Tool 'ms-settings:storagepolicies' }
    $results = New-Object Windows.Controls.Expander
    $results.Header = '本次清理结果'
    $results.IsExpanded = $false
    $script:resultBox = New-Object Windows.Controls.TextBox
    $script:resultBox.IsReadOnly = $true
    $script:resultBox.TextWrapping = 'Wrap'
    $script:resultBox.VerticalScrollBarVisibility = 'Auto'
    $script:resultBox.MinHeight = 100
    $script:resultBox.MaxHeight = 180
    $script:resultBox.Margin = '0,10,0,0'
    $results.Content = $script:resultBox
    [void]$stack.Children.Add($results)
    $note = New-Object Windows.Controls.TextBlock
    $note.Text = '运行日志用完自动删除，清理结果仅在本次显示。'
    $note.FontSize = 12
    $note.Foreground = '#806978'
    $note.TextWrapping = 'Wrap'
    $note.Margin = '0,12,0,0'
    [void]$stack.Children.Add($note)
    Refresh-Results
    $w.Show()
}

$clickTimer = New-Object Windows.Threading.DispatcherTimer
$clickTimer.Interval = [timespan]::FromMilliseconds([Windows.Forms.SystemInformation]::DoubleClickTime + 80)
$clickTimer.Add_Tick({
        $clickTimer.Stop(); Start-RandomPetAnimation 
    })
$pet.Add_MouseLeftButtonDown({
        if ($script:resizing) { return }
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
        if (-not $script:resizing -and -not $script:dragged -and -not $script:double -and -not $script:inputReminder -and -not $script:activeReminder) {
            $clickTimer.Stop(); $clickTimer.Start() 
        }; $script:down = $null 
    })
$menu = New-Object Windows.Controls.ContextMenu
$cleanItem = New-Object Windows.Controls.MenuItem
$cleanItem.Header = '清理C盘'
$cleanItem.Add_Click({
        $clickTimer.Stop()
        Start-Cleanup -Mode Basic
    })
[void]$menu.Items.Add($cleanItem)
$separator = New-Object Windows.Controls.Separator
[void]$menu.Items.Add($separator)
$more = New-Object Windows.Controls.MenuItem
$more.Header = '更多操作 / 查看结果'
$more.Add_Click({
        $clickTimer.Stop(); Show-Options 
    })
[void]$menu.Items.Add($more)
$remindersItem = New-Object Windows.Controls.MenuItem
$remindersItem.Header = '番茄时钟设置'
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
    if ($script:acting) { Restore-Idle }
    $status.Text = '视频播放失败'
    [void][Windows.MessageBox]::Show(('视频解码失败，请确认 Windows 已安装媒体功能。错误：' + $_.ErrorException.Message), '视频播放错误') 
}
$idle.Add_MediaFailed($mediaError)
$action.Add_MediaFailed($mediaError)
$pet.Add_Loaded({
        $script:watch.Start()
        $idle.Play(); if (-not(Test-Path -LiteralPath $script:reminderConfigPath)) {
            Save-ReminderConfig
        }; $script:reminderSchedulerTimer.Start(); Save-ReminderState 
    })
$pet.Add_Closed({
        Close-PetNotices
        [void](Clear-StoredCleanupLogs $paths)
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

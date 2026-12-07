function Show-CleanupSelection($Owner) {
    $dialog = New-Object Windows.Window
    $dialog.Title = '按类目确认清理C盘'
    $dialog.Owner = $Owner
    $dialog.WindowStartupLocation = 'CenterOwner'
    $dialog.Width = 580
    $dialog.Height = 650
    $dialog.MinHeight = 480
    $dialog.Background = '#FFF5FA'
    $dialog.FontFamily = 'Microsoft YaHei UI'
    $layout = New-Object Windows.Controls.DockPanel
    $layout.Margin = '18'
    $dialog.Content = $layout
    $footer = New-Object Windows.Controls.StackPanel
    [Windows.Controls.DockPanel]::SetDock($footer, 'Bottom')
    [void]$layout.Children.Add($footer)
    $roots = New-Object Windows.Controls.CheckBox
    $roots.Content = '同时删除可重建的浏览器缓存、D3DSCache 根目录'
    $roots.Margin = '0,12,0,8'
    [void]$footer.Children.Add($roots)
    $note = New-Object Windows.Controls.TextBlock
    $note.Text = '仅处理勾选类目，永久删除、不进回收站。Temp、Windows Temp、更新缓存等系统管理的根目录不删除；占用、链接或系统属性项目跳过。根目录未能清空时保留。需要管理员授权。'
    $note.TextWrapping = 'Wrap'
    $note.Foreground = '#806978'
    [void]$footer.Children.Add($note)
    $errorText = New-Object Windows.Controls.TextBlock
    $errorText.Foreground = '#A33865'
    $errorText.Margin = '0,8,0,8'
    [void]$footer.Children.Add($errorText)
    $buttons = New-Object Windows.Controls.WrapPanel
    [void]$footer.Children.Add($buttons)
    $confirm = New-Object Windows.Controls.Button
    $confirm.Content = '确认清理选中类目'
    $confirm.Padding = '14,9'
    [void]$buttons.Children.Add($confirm)
    $cancel = New-Object Windows.Controls.Button
    $cancel.Content = '取消'
    $cancel.IsCancel = $true
    $cancel.Padding = '14,9'
    $cancel.Margin = '10,0,0,0'
    [void]$buttons.Children.Add($cancel)
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = 'Auto'
    [void]$layout.Children.Add($scroll)
    $list = New-Object Windows.Controls.StackPanel
    $scroll.Content = $list
    $intro = New-Object Windows.Controls.TextBlock
    $intro.Text = '本次要清理哪些类目？默认均未选择。'
    $intro.FontSize = 18
    $intro.Margin = '0,0,0,14'
    [void]$list.Children.Add($intro)
    $definitions = @(
        @('UserTemp','用户临时文件','当前用户 AppData\Local\Temp 内普通文件；保留 Temp 根目录。'),
        @('SystemTemp','系统临时文件','Windows\Temp 内普通文件；保留 Temp 根目录。'),
        @('Browser','浏览器缓存','Chrome / Edge / Firefox 的已知缓存，不含密码、书签或浏览历史。'),
        @('Graphics','图形与系统界面缓存','D3DSCache、INetCache、缩略图；仅 D3DSCache 支持删除根目录。'),
        @('Reports','错误报告与崩溃转储','用户目录中的 WER 报告和 CrashDumps；删除后无法用于相应故障分析。'),
        @('Security','恶意软件快速扫描','运行系统 MRT 快速扫描；不是释放磁盘空间的保证。'),
        @('Updates','Windows 更新下载缓存','SoftwareDistribution\Download 内文件；临时暂停并恢复更新服务。'),
        @('StorageSense','Windows 存储感知','按系统已有规则运行，可能涉及回收站、下载和云文件；请先核对系统存储感知设置。')
    )
    $checks = @()
    foreach ($definition in $definitions) {
        $check = New-Object Windows.Controls.CheckBox
        $check.Tag = $definition[0]
        $check.IsChecked = $false
        $check.Margin = '0,0,0,14'
        $text = New-Object Windows.Controls.TextBlock
        $text.Text = $definition[1] + "`n" + $definition[2]
        $text.TextWrapping = 'Wrap'
        $text.MaxWidth = 480
        $check.Content = $text
        [void]$list.Children.Add($check)
        $checks += $check
    }
    $confirm.Add_Click({
        $chosen = @($checks | Where-Object IsChecked | ForEach-Object Tag)
        if (-not $chosen.Count) {$errorText.Text='请至少选择一个类目，或取消。';return}
        $dialog.DialogResult = $true
    })
    $cancel.Add_Click({$dialog.DialogResult = $false})
    if ($dialog.ShowDialog() -ne $true) {return $null}
    $chosen = @($checks | Where-Object IsChecked | ForEach-Object Tag)
    $groups = @($chosen | Where-Object {$_ -in @('Browser','Graphics','Reports')})
    $tasks = @($chosen | Where-Object {$_ -notin @('Browser','Graphics','Reports')})
    if ($groups.Count) {$tasks += 'Caches'}
    return [pscustomobject]@{TaskIds=$tasks;CacheGroups=$groups;RemoveRoots=[bool]$roots.IsChecked}
}

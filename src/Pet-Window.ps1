$script:petNotices = @{}
$script:resizing = $false
function Update-PetNotice([string]$Kind, [string]$Text) {
    if ($script:petNotices.ContainsKey($Kind) -and $script:petNotices[$Kind].Text.Text -cne $Text) { $script:petNotices[$Kind].Text.Text = $Text }
}
function Show-PetNotice([string]$Kind, [string]$Title, [string]$Text, $Content=$null) {
    if (-not $script:petNotices.ContainsKey($Kind)) {
        $window = New-Object Windows.Window
        $window.Owner = $pet
        $window.Title = $Title
        $window.Width = 340
        $window.SizeToContent = 'Height'
        $window.MaxHeight = 420
        $window.ResizeMode = 'NoResize'
        $window.ShowInTaskbar = $false
        $window.Background = '#FFF5FA'
        $window.FontFamily = 'Microsoft YaHei UI'
        $stack = New-Object Windows.Controls.StackPanel
        $stack.Margin = '18'
        $body = New-Object Windows.Controls.TextBlock
        $body.TextWrapping = 'Wrap'
        $body.FontSize = 14
        $body.Foreground = '#8C2854'
        $scroll = New-Object Windows.Controls.ScrollViewer
        $scroll.VerticalScrollBarVisibility = 'Auto'
        $scroll.MaxHeight = 300
        $scroll.Content = $body
        [void]$stack.Children.Add($scroll)
        if ($Content) {
            if ($Content.Parent) { [void]$Content.Parent.Children.Remove($Content) }
            [void]$stack.Children.Add($Content)
        }
        $window.Content = $stack
        $window.Tag = $Kind
        $window.Add_Closing({param($sender,$event)
            if (-not $script:closingPetNotices) {
                $event.Cancel=$true
                if ($sender.Tag -eq 'Reminder' -and $script:activeReminder) { Stop-ReminderAnimation 'Skipped' }
                $sender.Hide()
            }
        })
        $script:petNotices[$Kind] = @{Window=$window;Text=$body}
    }
    $notice = $script:petNotices[$Kind]
    $notice.Window.Title = $Title
    $notice.Text.Text = $Text
    $area = [Windows.SystemParameters]::WorkArea
    $notice.Window.Left = [Math]::Max($area.Left,[Math]::Min($pet.Left+$pet.Width+10,$area.Right-350))
    $notice.Window.Top = [Math]::Max($area.Top,[Math]::Min($pet.Top,$area.Bottom-420))
    if (-not $notice.Window.IsVisible) { $notice.Window.Show() }
}
function Hide-PetNotice([string]$Kind) {
    if ($script:petNotices.ContainsKey($Kind)) { $script:petNotices[$Kind].Window.Hide() }
}
function Close-PetNotices {
    $script:closingPetNotices=$true
    foreach ($notice in @($script:petNotices.Values)) { $notice.Window.Close() }
    $script:petNotices.Clear()
}
function Set-PetCornerSize([double]$DeltaX,[double]$DeltaY) {
    $start=$script:resizeStart
    if (-not $start) { return }
    $horizontal=if($start.Corner.Contains('W')){-$DeltaX}else{$DeltaX}
    $vertical=if($start.Corner.Contains('N')){-$DeltaY}else{$DeltaY}
    $change=if([Math]::Abs($horizontal) -ge [Math]::Abs($vertical)){$horizontal}else{$vertical}
    $size=[Math]::Max($pet.MinWidth,[Math]::Min($pet.MaxWidth,$start.Width+$change))
    $pet.Width=$size
    $pet.Height=$size
    if($start.Corner.Contains('W')){$pet.Left=$start.Left+$start.Width-$size}
    if($start.Corner.Contains('N')){$pet.Top=$start.Top+$start.Height-$size}
}
function Initialize-PetCorners {
    foreach($name in @('ResizeNW','ResizeNE','ResizeSW','ResizeSE')) {
        $corner=$pet.FindName($name)
        $corner.Add_DragStarted({param($sender,$event)
            $clickTimer.Stop()
            $script:resizing=$true
            $script:dragged=$true
            $script:down=$null
            $pointer=[Windows.Forms.Cursor]::Position
            $source=[Windows.PresentationSource]::FromVisual($pet)
            $scale=if($source){$source.CompositionTarget.TransformFromDevice.M11}else{1}
            $script:resizeStart=@{Corner=[string]$sender.Tag;Width=$pet.Width;Height=$pet.Height;Left=$pet.Left;Top=$pet.Top;X=$pointer.X;Y=$pointer.Y;Scale=$scale}
            $event.Handled=$true
        })
        $corner.Add_DragDelta({param($sender,$event)
            $pointer=[Windows.Forms.Cursor]::Position
            Set-PetCornerSize (($pointer.X-$script:resizeStart.X)*$script:resizeStart.Scale) (($pointer.Y-$script:resizeStart.Y)*$script:resizeStart.Scale)
            $event.Handled=$true
        })
        $corner.Add_DragCompleted({param($sender,$event)
            $script:resizing=$false
            $script:resizeStart=$null
            $script:dragged=$true
            $script:down=$null
            $clickTimer.Stop()
            $event.Handled=$true
        })
    }
}

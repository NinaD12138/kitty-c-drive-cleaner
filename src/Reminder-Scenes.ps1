$script:reminderBitmaps=@{}; $script:reminderBrushes=@{}
function Get-ReminderBitmap([string]$name) {
 if(-not $script:reminderBitmaps.ContainsKey($name)) {
  $path=Join-Path $assetRoot ('reminders\'+$name+'.png')
  $bitmap=New-Object Windows.Media.Imaging.BitmapImage
  $bitmap.BeginInit();$bitmap.CacheOption=[Windows.Media.Imaging.BitmapCacheOption]::OnLoad;$bitmap.UriSource=[uri]$path;$bitmap.EndInit();$bitmap.Freeze()
  $script:reminderBitmaps[$name]=$bitmap
 }
 return $script:reminderBitmaps[$name]
}
function Get-ReminderPose([string]$atlas,[int]$index,[int]$columns,[int]$rows) {
 $key=$atlas+':'+$index
 if(-not $script:reminderBrushes.ContainsKey($key)) {
  $brush=New-Object Windows.Media.ImageBrush((Get-ReminderBitmap $atlas))
  $brush.ViewboxUnits=[Windows.Media.BrushMappingMode]::RelativeToBoundingBox
  $x=($index%$columns)/[double]$columns;$y=([Math]::Floor($index/$columns))/[double]$rows;$width=1.0/$columns;$height=1.0/$rows
  $brush.Viewbox=[Windows.Rect]::new($x,$y,$width,$height)
  $brush.Stretch=[Windows.Media.Stretch]::Fill;$brush.Freeze();$script:reminderBrushes[$key]=$brush
 }
 return $script:reminderBrushes[$key]
}
function Initialize-ReminderCanvas {
 $script:reminderView=New-Object Windows.Controls.Viewbox;$script:reminderView.Stretch='UniformToFill';$script:reminderView.Visibility='Collapsed';$script:reminderView.IsHitTestVisible=$false
 $script:sceneCanvas=New-Object Windows.Controls.Canvas;$script:sceneCanvas.Width=540;$script:sceneCanvas.Height=540;$script:sceneCanvas.ClipToBounds=$true;$script:reminderView.Child=$script:sceneCanvas
 $script:sceneBackground=New-Object Windows.Controls.Image;$script:sceneBackground.Width=540;$script:sceneBackground.Height=540;$script:sceneBackground.Stretch='Fill';[void]$script:sceneCanvas.Children.Add($script:sceneBackground)
 $script:sceneShadow=New-Object Windows.Shapes.Ellipse;$script:sceneShadow.Fill='#553B2631';$script:sceneShadow.Width=170;$script:sceneShadow.Height=16;[void]$script:sceneCanvas.Children.Add($script:sceneShadow)
 $script:actorA=New-Object Windows.Shapes.Rectangle;$script:actorB=New-Object Windows.Shapes.Rectangle
 foreach($actor in @($script:actorA,$script:actorB)) { $actor.Width=300;$actor.Height=300;$actor.RenderTransformOrigin=New-Object Windows.Point(.5,.75);[void]$script:sceneCanvas.Children.Add($actor) }
 $script:waterStream=New-Object Windows.Shapes.Rectangle;$script:waterStream.Width=4;$script:waterStream.Height=34;$script:waterStream.Fill='#BB8CDAFF';[Windows.Controls.Canvas]::SetLeft($script:waterStream,389);[Windows.Controls.Canvas]::SetTop($script:waterStream,237);[void]$script:sceneCanvas.Children.Add($script:waterStream)
 $script:sceneCard=New-Object Windows.Controls.Border;$script:sceneCard.Width=450;$script:sceneCard.Padding='25';$script:sceneCard.CornerRadius='22';$script:sceneCard.Background='#F9FFF6FA';[Windows.Controls.Canvas]::SetLeft($script:sceneCard,45);[Windows.Controls.Canvas]::SetTop($script:sceneCard,155)
 $cardStack=New-Object Windows.Controls.StackPanel;$script:sceneCard.Child=$cardStack
 $script:sceneCardTitle=New-Object Windows.Controls.TextBlock;$script:sceneCardTitle.FontSize=30;$script:sceneCardTitle.Foreground='#A33865';$script:sceneCardTitle.TextWrapping='Wrap';[void]$cardStack.Children.Add($script:sceneCardTitle)
 $script:sceneCardBody=New-Object Windows.Controls.TextBlock;$script:sceneCardBody.FontSize=21;$script:sceneCardBody.Margin='0,18,0,0';$script:sceneCardBody.TextWrapping='Wrap';[void]$cardStack.Children.Add($script:sceneCardBody)
 [void]$script:sceneCanvas.Children.Add($script:sceneCard);[void]$surface.Children.Add($script:reminderView)
 $script:reminderSkip=New-Object Windows.Controls.Button;$script:reminderSkip.Content='跳过';$script:reminderSkip.Padding='14,7';$script:reminderSkip.Margin='8';$script:reminderSkip.HorizontalAlignment='Right';$script:reminderSkip.VerticalAlignment='Bottom';$script:reminderSkip.Background='#F8FFF4F9';$script:reminderSkip.Foreground='#A33865';$script:reminderSkip.Visibility='Collapsed'
 $script:reminderSkip.Add_Click({Stop-ReminderAnimation 'Skipped'});[void]$surface.Children.Add($script:reminderSkip)
 $script:reminderStatus=New-Object Windows.Controls.TextBlock;$script:reminderStatus.TextWrapping='Wrap';$script:reminderStatus.TextAlignment='Center';$script:reminderStatus.VerticalAlignment='Center';$script:reminderStatus.HorizontalAlignment='Center';$script:reminderStatus.Foreground='#A33865';$script:reminderStatus.Visibility='Collapsed';[Windows.Controls.Grid]::SetRow($script:reminderStatus,0);[void]$status.Parent.Children.Add($script:reminderStatus)
}
function Set-ReminderActor($brushA,$brushB,[double]$mix,[double]$left,[double]$top,[double]$size,[double]$angle=0,[double]$scale=1) {
 $script:actorA.Fill=$brushA;$script:actorB.Fill=$brushB;$script:actorA.Opacity=1-$mix;$script:actorB.Opacity=$mix
 foreach($actor in @($script:actorA,$script:actorB)) {
  $actor.Width=$size;$actor.Height=$size;[Windows.Controls.Canvas]::SetLeft($actor,$left);[Windows.Controls.Canvas]::SetTop($actor,$top)
  $transform=New-Object Windows.Media.TransformGroup
  [void]$transform.Children.Add((New-Object Windows.Media.ScaleTransform($scale,$scale)))
  [void]$transform.Children.Add((New-Object Windows.Media.RotateTransform($angle)))
  $actor.RenderTransform=$transform
 }
 $script:sceneShadow.Opacity=.28;[Windows.Controls.Canvas]::SetLeft($script:sceneShadow,$left+$size*.5-85);[Windows.Controls.Canvas]::SetTop($script:sceneShadow,$top+$size*.93)
}
function Draw-ReminderFrame($item,$frame) {
 $key=$frame.Stage.Key;$t=[double]$frame.Local;$p=[double]$frame.Progress
 $script:reminderView.Opacity=1;$script:waterStream.Opacity=0;$script:sceneCard.Visibility='Collapsed';$script:sceneBackground.Opacity=1
 $scene=if($item.Kind -eq 'Eye'){'mountain'}elseif($item.Kind -eq 'Water'){'water-room'}elseif($item.Kind -eq 'Exercise'){'gym'}else{''}
 if($scene) {$script:sceneBackground.Source=Get-ReminderBitmap $scene} else {$script:sceneBackground.Opacity=0}
 switch($key) {
  'climb' {
   $pose=[int]([Math]::Floor($t/.35)%2);$a=Get-ReminderPose 'hiker-atlas' $pose 2 2
   Set-ReminderActor $a $a 0 (15+170*$p) (250-110*$p-4*[Math]::Abs([Math]::Sin($t*9))) 260 (-3*[Math]::Sin($t*9))
  }
  'sunrise' {$a=Get-ReminderPose 'hiker-atlas' 2 2 2;Set-ReminderActor $a $a 0 155 120 280 0 (1+.008*[Math]::Sin($t))}
  'meditate' {$a=Get-ReminderPose 'hiker-atlas' 3 2 2;Set-ReminderActor $a $a 0 135 130 300 0 (1+.018*[Math]::Sin($t*[Math]::PI/4))}
  'wave' {$pose=[int]([Math]::Floor($t/.45)%2);$a=Get-ReminderPose 'water-atlas' $pose 3 2;Set-ReminderActor $a $a 0 80 120 350 (2*[Math]::Sin($t*3))}
  'fill' {$a=Get-ReminderPose 'water-atlas' 2 3 2;Set-ReminderActor $a $a 0 140 130 320;$script:waterStream.Opacity=.7+.2*[Math]::Sin($t*15);$script:waterStream.Height=25+8*$p}
  'drink' {$a=Get-ReminderPose 'water-atlas' 3 3 2;Set-ReminderActor $a $a 0 125 (160+2*[Math]::Sin($t*5)) 325 (-3*[Math]::Sin($t*2))}
  'return' {$pose=4+[int]([Math]::Floor($t/.32)%2);$a=Get-ReminderPose 'water-atlas' $pose 3 2;Set-ReminderActor $a $a 0 (150-500*$p) (170-3*[Math]::Abs([Math]::Sin($t*10))) 320;$script:reminderView.Opacity=1-[Math]::Pow($p,3)}
  {$_ -in @('cat','side','bridge','stretch')} {
   $first=if($key -eq 'cat'){0}elseif($key -eq 'side'){2}elseif($key -eq 'bridge'){4}else{6}
   $period=if($key -eq 'cat'){4.5}else{6.0};$cycle=($t%$period)/$period
   $mix=if($cycle -lt .47){0}elseif($cycle -lt .50){($cycle-.47)/.03}elseif($cycle -lt .97){1}else{1-($cycle-.97)/.03}
   $a=Get-ReminderPose 'pilates-atlas' $first 4 2;$b=Get-ReminderPose 'pilates-atlas' ($first+1) 4 2
   $top=if($key -eq 'stretch'){30}elseif($key -eq 'cat'){40}else{65}
   Set-ReminderActor $a $b $mix 60 $top 420 0 (1+.006*[Math]::Sin($t*2))
   [Windows.Controls.Canvas]::SetTop($script:sceneShadow,410);$script:sceneShadow.Opacity=.12
  }
  default {
   $script:actorA.Opacity=0;$script:actorB.Opacity=0;$script:sceneShadow.Opacity=0;$script:sceneCard.Visibility='Visible';$script:sceneCardTitle.Text=$item.Name;$script:sceneCardBody.Text=$item.Message
  }
 }
 $second=Format-ReminderCountdown $frame.StageRemaining
 if($item.Message){$message=$item.Message;if($message.Length -gt 30){$message=$message.Substring(0,30)+'…'};$second+=' · '+$message}
 $caption=if($item.Kind -eq 'Eye'){'休息一下吧~'}else{$item.Name+' · '+$frame.Stage.Title}
 $script:reminderStatus.Text=$caption+"`n"+$second
}

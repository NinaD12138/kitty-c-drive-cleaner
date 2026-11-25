function Get-MigrationExtensions {
 return @('.mp4','.mkv','.avi','.mov','.wmv','.webm','.mp3','.wav','.flac','.zip','.7z','.rar','.iso','.pdf','.pptx','.docx','.xlsx','.jpg','.jpeg','.png','.psd','.tif','.tiff','.msi','.exe')
}
function Get-DataRoots {
 $roots=New-Object 'System.Collections.Generic.List[string]'
 foreach($name in @('Desktop','MyDocuments','MyPictures','MyVideos','MyMusic')) {
  $p=[Environment]::GetFolderPath($name)
  if($p -and $p.StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase)) { $roots.Add($p.TrimEnd('\')) }
 }
 $downloads=Join-Path $env:USERPROFILE 'Downloads'
 try {
  $v=(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}'
  if($v) { $downloads=[Environment]::ExpandEnvironmentVariables($v) }
 } catch {}
 if($downloads.StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase)) { $roots.Add($downloads.TrimEnd('\')) }
 @($roots | Sort-Object -Unique)
}
function Test-PlainPath([string]$path) {
 try {
  $p=Get-Item -LiteralPath $path -Force -ErrorAction Stop
  while($null -ne $p) {
   if(([long]$p.Attributes -band 0x441400) -ne 0) { return $false }
   if(($p.Attributes -band [IO.FileAttributes]::System) -and $p.FullName.TrimEnd('\') -ne [IO.Path]::GetPathRoot($p.FullName).TrimEnd('\')) { return $false }
   if($p.PSIsContainer) { $p=$p.Parent } else { $p=$p.Directory }
  }
  return $true
 } catch { return $false }
}
function Get-MigrationCandidates([string]$excludeBase,[long]$minimum=50MB) {
 $allowed=@(Get-MigrationExtensions)
 $roots=@(Get-DataRoots); $queue=New-Object 'System.Collections.Generic.Queue[string]'
 foreach($root in $roots) { if((Test-Path -LiteralPath $root -PathType Container) -and (Test-PlainPath $root)) { $queue.Enqueue($root) } }
 $seen=@{}; $rows=New-Object 'System.Collections.Generic.List[object]'
 $count=0; $skip=0; $limited=$false; $deadline=(Get-Date).AddMinutes(2)
 while($queue.Count -gt 0) {
  if($count -ge 100000 -or (Get-Date) -gt $deadline) { $limited=$true; break }
  $dir=$queue.Dequeue()
  if($seen.ContainsKey($dir)) { continue }; $seen[$dir]=$true
  if($excludeBase -and ($dir -eq $excludeBase -or $dir.StartsWith($excludeBase+'\',[StringComparison]::OrdinalIgnoreCase))) { continue }
  if(-not (Test-PlainPath $dir)) { $skip++; continue }
  $readErrors=@()
  foreach($item in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue -ErrorVariable readErrors)) {
   if($count -ge 100000 -or (Get-Date) -gt $deadline) { $limited=$true; break }
   $count++
   if(([long]$item.Attributes -band 0x441404) -ne 0) { $skip++; continue }
   if($item.PSIsContainer) {
    if($item.Name -notmatch '^(?i:AppData|Windows|Program Files|ProgramData|WindowsApps|node_modules|\.git|\.venv|venv|\.svn)$') { $queue.Enqueue($item.FullName) }
    continue
   }
   $ext=$item.Extension.ToLowerInvariant()
   if($item.Length -lt $minimum -or $allowed -notcontains $ext) { continue }
   if($ext -in @('.exe','.msi') -and $item.FullName -notmatch '(?i)\\Downloads\\') { continue }
   $rows.Add([pscustomobject]@{Name=$item.Name;Source=$item.FullName;Bytes=[long]$item.Length;SizeText=(Format-Space $item.Length);Kind='个人文件，请确认用途';Modified=$item.LastWriteTime.ToString('yyyy-MM-dd');State='待确认';Selected=$false})
  }
  if($readErrors.Count) { $skip+=$readErrors.Count }
 }
 [pscustomobject]@{Items=@($rows | Sort-Object Bytes -Descending | Select-Object -First 200);Scanned=$count;Skipped=$skip;Limited=$limited;Roots=$roots}
}

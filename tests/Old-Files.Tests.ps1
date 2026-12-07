$ErrorActionPreference='Stop'
$source=Join-Path (Split-Path $PSScriptRoot -Parent) 'src\cleanup'
. (Join-Path $source 'Cleanup-Files.ps1')
. (Join-Path $source 'Old-Files.ps1')
$fixture=Join-Path $PSScriptRoot ('.scratch-old-files-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
$old=Join-Path $fixture 'old.txt';$new=Join-Path $fixture 'new.txt';$locked=Join-Path $fixture 'locked.txt'
[IO.File]::WriteAllText($old,'old');[IO.File]::SetLastWriteTime($old,(Get-Date).AddDays(-200))
[IO.File]::WriteAllText($new,'recent');[IO.File]::WriteAllText($locked,'locked')
$rows=@(Get-OldDownloadFiles -Root $fixture -Days 180)
if($rows.Count -ne 1 -or $rows[0].Path -ne $old -or $rows[0].Selected){throw 'Age/default-selection failure'}
$rows=@(Get-OldDownloadFiles -Root $fixture -Days 0)
if($rows.Count -ne 3){throw 'All-files scan failed'}
$row=$rows|Where-Object Path -eq $new
[IO.File]::AppendAllText($new,'changed')
$blocked=$false;try{Remove-ReviewedDownload $fixture $row}catch{$blocked=$true}
if(-not $blocked -or -not (Test-Path -LiteralPath $new)){throw 'Changed file not protected'}
$handle=[IO.File]::Open($locked,'Open','ReadWrite','None')
try{
 $row=$rows|Where-Object Path -eq $locked
 $blocked=$false;try{Remove-ReviewedDownload $fixture $row}catch{$blocked=$true}
 if(-not $blocked -or -not (Test-Path -LiteralPath $locked)){throw 'Locked file not protected'}
}finally{$handle.Dispose()}
$row=$rows|Where-Object Path -eq $old
Remove-ReviewedDownload $fixture $row
if(Test-Path -LiteralPath $old){throw 'Reviewed deletion failed'}
$outside=Join-Path (Split-Path $fixture -Parent) ('.scratch-outside-'+[guid]::NewGuid().ToString('N')+'.txt')
[IO.File]::WriteAllText($outside,'outside')
try{
 $item=Get-Item -LiteralPath $outside
 $entry=[pscustomobject]@{Path=$outside;Bytes=$item.Length;Stamp=$item.LastWriteTimeUtc.Ticks}
 $blocked=$false;try{Remove-ReviewedDownload $fixture $entry}catch{$blocked=$true}
 if(-not $blocked -or -not (Test-Path -LiteralPath $outside)){throw 'Scope escape not blocked'}
}finally{Remove-Item -LiteralPath $outside -Force}
'PASS: age filtering, all-file scan, default deselection, changed/locked file rejection, scope escape rejection, reviewed fixture deletion. No user files touched.'

} finally {
 $resolved=[IO.Path]::GetFullPath($fixture)
 $expected=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')+'\.scratch-old-files-'
 if(-not $resolved.StartsWith($expected,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid fixture cleanup path'}
 Remove-Item -LiteralPath $resolved -Recurse -Force
}

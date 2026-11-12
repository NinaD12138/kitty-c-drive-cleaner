. (Join-Path $PSScriptRoot 'Inventory.ps1')
. (Join-Path $PSScriptRoot 'Storage.ps1')
function Assert-MigrationPaths([string]$source,[string]$targetDirectory) {
 $src=[IO.Path]::GetFullPath($source); $target=[IO.Path]::GetFullPath($targetDirectory)
 if($target.Length -gt 3) { $target=$target.TrimEnd('\') }
 if(-not $src.StartsWith('C:\',[StringComparison]::OrdinalIgnoreCase)) { throw '只迁移 C 盘个人文件。' }
 $inside=$false
 foreach($root in @(Get-DataRoots)) { if($src.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { $inside=$true } }
 if(-not $inside) { throw '源文件不在受支持的个人目录。' }
 if($src -match '(?i)\\(AppData|Windows|Program Files|ProgramData|WindowsApps|node_modules|\.git|\.venv)\\') { throw '不迁移系统或程序数据目录。' }
 $own=[IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\')
 if($src.StartsWith($own+'\',[StringComparison]::OrdinalIgnoreCase)) { throw '不迁移正在使用的桌宠文件。' }
 if($target -notmatch '^[D-Zd-zABab]:\\') { throw '目标必须是 C 盘以外的本地磁盘。' }
 if(-not (Test-PlainPath $src) -or -not (Test-PlainPath $target)) { throw '目录或文件是链接、云占位、系统属性，或不可访问。' }
 $file=Get-Item -LiteralPath $src -Force
 if($file.PSIsContainer) { throw '只迁移文件，不整体搬动目录。' }
 $allowed=@('.mp4','.mkv','.avi','.mov','.wmv','.webm','.mp3','.wav','.flac','.zip','.7z','.rar','.iso','.pdf','.pptx','.docx','.xlsx','.jpg','.jpeg','.png','.psd','.tif','.tiff','.msi','.exe')
 $ext=$file.Extension.ToLowerInvariant()
 if($allowed -notcontains $ext -or ($ext -in @('.exe','.msi') -and $src -notmatch '(?i)\\Downloads\\')) { throw '文件类型不在迁移范围。' }
 $drive=New-Object IO.DriveInfo([IO.Path]::GetPathRoot($target))
 if(-not $drive.IsReady -or $drive.DriveType -ne [IO.DriveType]::Fixed) { throw '请选择就绪的本地固定磁盘。' }
 if($drive.AvailableFreeSpace -lt ($file.Length+64MB)) { throw '目标盘空间不足，请保留至少 0.0625 G 余量。' }
 $dest=Join-Path $target $file.Name
 if([IO.File]::Exists($dest) -or [IO.Directory]::Exists($dest)) { throw '目标有同名项目，不覆盖。' }
 [pscustomobject]@{Source=$src;Destination=$dest;Bytes=[long]$file.Length}
}
function Initialize-VerifiedTransfer {
 if('KittyVerifiedTransfer' -as [type]) { return }
 Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;
public static class KittyVerifiedTransfer {
 [StructLayout(LayoutKind.Sequential)] private struct Disposition { public byte DeleteFile; }
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
 private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint creation,uint flags,IntPtr template);
 [DllImport("kernel32.dll", SetLastError=true)]
 private static extern bool SetFileInformationByHandle(SafeFileHandle handle,int informationClass,ref Disposition value,uint size);
 public static long Move(string source,string destination) {
  bool created=false,verified=false; long length=0;
  try {
   using(SafeFileHandle handle=CreateFile(source,0x80010000,1,IntPtr.Zero,3,0x08000000,IntPtr.Zero)) {
    if(handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(),"源文件被占用或无权限，未迁移");
    using(FileStream input=new FileStream(handle,FileAccess.Read)) {
     length=input.Length;
     using(FileStream output=new FileStream(destination,FileMode.CreateNew,FileAccess.ReadWrite,FileShare.Read)) {
      created=true; input.CopyTo(output,1024*1024); output.Flush(true);
      if(output.Length!=length) throw new IOException("副本长度不一致，保留原文件");
      input.Position=0; output.Position=0;
      using(SHA256 sha=SHA256.Create()) {
       byte[] first=sha.ComputeHash(input),second=sha.ComputeHash(output);
       if(!Convert.ToBase64String(first).Equals(Convert.ToBase64String(second))) throw new IOException("SHA-256 校验失败，保留原文件");
      }
      verified=true;
     }
     Disposition disposition=new Disposition(); disposition.DeleteFile=1;
     if(!SetFileInformationByHandle(handle,4,ref disposition,1)) throw new Win32Exception(Marshal.GetLastWin32Error(),"副本已校验，无法移除原件，原件仍保留");
    }
   }
   return length;
  } catch {
   if(created && !verified) { try { File.Delete(destination); } catch {} }
   throw;
  }
 }
}
'@
}
function Invoke-VerifiedMigration([string]$source,[string]$targetDirectory) {
 $paths=Assert-MigrationPaths $source $targetDirectory
 $before=Get-CDriveSnapshot; Initialize-VerifiedTransfer
 $bytes=[KittyVerifiedTransfer]::Move($paths.Source,$paths.Destination)
 [pscustomobject]@{Source=$paths.Source;Destination=$paths.Destination;Bytes=$bytes;Before=$before;After=(Get-CDriveSnapshot);Time=(Get-Date).ToString('o');Status='已校验并迁移'}
}

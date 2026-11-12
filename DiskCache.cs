using System;
using System.Runtime.InteropServices;
using Microsoft.Win32;
namespace KittyCleanup {
 [ComImport, Guid("8FCE5227-04DA-11d1-A004-00805F8ABE06"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 public interface IEmptyVolumeCache {
  [PreserveSig] int Initialize(IntPtr key, [MarshalAs(UnmanagedType.LPWStr)] string volume, out IntPtr name, out IntPtr description, ref uint flags);
  [PreserveSig] int GetSpaceUsed(out ulong bytes, IEmptyVolumeCacheCallBack callback);
  [PreserveSig] int Purge(ulong bytes, IEmptyVolumeCacheCallBack callback);
  [PreserveSig] int ShowProperties(IntPtr hwnd);
  [PreserveSig] int Deactivate(out uint flags);
 }
 [ComVisible(true), Guid("6E793361-73C6-11D0-8469-00AA00442901"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 public interface IEmptyVolumeCacheCallBack {
  [PreserveSig] int ScanProgress(ulong bytes, uint flags, [MarshalAs(UnmanagedType.LPWStr)] string status);
  [PreserveSig] int PurgeProgress(ulong freed, ulong target, uint flags, [MarshalAs(UnmanagedType.LPWStr)] string status);
 }
 [ComVisible(true), ClassInterface(ClassInterfaceType.None)]
 public class Callback : IEmptyVolumeCacheCallBack {
  public int ScanProgress(ulong bytes,uint flags,string status){return 0;}
  public int PurgeProgress(ulong freed,ulong target,uint flags,string status){return 0;}
 }
 public static class DiskCache {
  public static readonly string[] Allowed = {"Internet Cache Files","D3D Shader Cache","Thumbnail Cache","Delivery Optimization Files","Windows Error Reporting Files"};
  public static void Clean(string category) {
   if(Array.IndexOf(Allowed,category)<0) throw new ArgumentException("Unsupported cache category");
   using(var key=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\"+category,false)) {
    if(key==null) throw new InvalidOperationException("Cache handler unavailable: "+category);
    Guid clsid=new Guid(Convert.ToString(key.GetValue("")));
    object instance=Activator.CreateInstance(Type.GetTypeFromCLSID(clsid,true));
    IntPtr name=IntPtr.Zero,description=IntPtr.Zero; bool initialized=false;
    try {
     var handler=(IEmptyVolumeCache)instance;
     uint flags=0x0040 | 0x0080;
     int result=handler.Initialize(key.Handle.DangerousGetHandle(),@"C:\",out name,out description,ref flags);
     Marshal.ThrowExceptionForHR(result);
     if(result!=0) throw new InvalidOperationException("Handler initialization returned "+result);
     initialized=true;
     ulong bytes;var callback=new Callback();
     result=handler.GetSpaceUsed(out bytes,callback);Marshal.ThrowExceptionForHR(result);
     if(result!=0) throw new InvalidOperationException("Cache scan incomplete: "+result);
     if(bytes>0){result=handler.Purge(bytes,callback);Marshal.ThrowExceptionForHR(result);if(result!=0)throw new InvalidOperationException("Cache purge incomplete: "+result);}
    } finally {
     if(initialized){uint flags;((IEmptyVolumeCache)instance).Deactivate(out flags);}
     if(name!=IntPtr.Zero)Marshal.FreeCoTaskMem(name);
     if(description!=IntPtr.Zero)Marshal.FreeCoTaskMem(description);
     if(Marshal.IsComObject(instance))Marshal.FinalReleaseComObject(instance);
    }
   }
  }
 }
}



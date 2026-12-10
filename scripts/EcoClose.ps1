# EcoClose v0.1 - explicit launch, no resident global monitor.
# Only use with applications whose root process owns the entire session.
param(
 [Parameter(Mandatory=$true)][string]$Exe,
 [ValidateRange(5,120)][int]$GraceSeconds=20,
 [switch]$CloseResidual
)
$ErrorActionPreference='Stop'
$Exe=(Resolve-Path -LiteralPath $Exe).ProviderPath
if ([IO.Path]::GetExtension($Exe) -ne '.exe') { throw 'Only executable files are supported.' }
$name=[IO.Path]::GetFileNameWithoutExtension($Exe)
if (Get-Process -Name $name -ErrorAction SilentlyContinue) { throw 'Application already running; close it normally first.' }
if (-not ('EcoClose.Session' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Threading;
namespace EcoClose {
 public static class Session {
 [StructLayout(LayoutKind.Sequential)] struct Basic {
 public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
 public uint LimitFlags;
 public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
 public uint ActiveProcessLimit;
 public UIntPtr Affinity;
 public uint PriorityClass, SchedulingClass;
 }
 [StructLayout(LayoutKind.Sequential)] struct IO {
 public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount, ReadTransferCount, WriteTransferCount, OtherTransferCount;
 }
 [StructLayout(LayoutKind.Sequential)] struct Extended {
 public Basic BasicLimitInformation; public IO IoInfo;
 public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
 }
 [StructLayout(LayoutKind.Sequential)] struct Accounting {
 public long TotalUserTime, TotalKernelTime, ThisPeriodTotalUserTime, ThisPeriodTotalKernelTime;
 public uint TotalPageFaultCount, TotalProcesses, ActiveProcesses, TotalTerminatedProcesses;
 }
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct Startup {
 public uint cb; public string reserved, desktop, title;
 public uint x,y,xSize,ySize,xChars,yChars,fill,flags;
 public ushort show, reserved2; public IntPtr reservedPtr, stdin, stdout, stderr;
 }
 [StructLayout(LayoutKind.Sequential)] struct ProcessInfo {
 public IntPtr process, thread; public uint pid, tid;
 }
 [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr CreateJobObject(IntPtr a, string n);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetInformationJobObject(IntPtr j,int c,ref Extended i,uint s);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr j,int c,out Accounting i,uint s,IntPtr ret);
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern bool CreateProcess(string app,StringBuilder cmd,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string dir,ref Startup si,out ProcessInfo pi);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr j,IntPtr p);
 [DllImport("kernel32.dll",SetLastError=true)] static extern uint ResumeThread(IntPtr t);
 [DllImport("kernel32.dll",SetLastError=true)] static extern uint WaitForSingleObject(IntPtr h,uint ms);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateProcess(IntPtr p,uint code);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateJobObject(IntPtr j,uint code);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
 static void Check(bool ok) { if(!ok) throw new Win32Exception(Marshal.GetLastWin32Error()); }
 static uint Active(IntPtr j) { Accounting a; Check(QueryInformationJobObject(j,1,out a,(uint)Marshal.SizeOf(typeof(Accounting)),IntPtr.Zero)); return a.ActiveProcesses; }
 public static void Run(string exe,int grace,bool closeResidual) {
 IntPtr j=CreateJobObject(IntPtr.Zero,null); Check(j!=IntPtr.Zero);
 ProcessInfo p=new ProcessInfo(); bool assigned=false; bool resumed=false;
 try {
 // Deliberately no kill-on-close: a launcher crash must not destroy unsaved documents.
 Startup s=new Startup(); s.cb=(uint)Marshal.SizeOf(typeof(Startup));
 Check(CreateProcess(exe,new StringBuilder("\""+exe+"\""),IntPtr.Zero,IntPtr.Zero,false,4,IntPtr.Zero,System.IO.Path.GetDirectoryName(exe),ref s,out p));
 Check(AssignProcessToJobObject(j,p.process)); assigned=true;
 Check(ResumeThread(p.thread)!=0xffffffff); resumed=true;
 uint w=WaitForSingleObject(p.process,0xffffffff); Check(w==0);
 // Root exit is not always equivalent to application exit. Allow descendants to finish.
 DateTime until=DateTime.UtcNow.AddSeconds(grace);
 while(Active(j)>0 && DateTime.UtcNow<until) Thread.Sleep(500);
 if(Active(j)>0) {
 // Do not terminate a child which may own an active document or window.
 if(closeResidual) {
 Check(TerminateJobObject(j,1));
 DateTime deadline=DateTime.UtcNow.AddSeconds(10);
 while(Active(j)>0 && DateTime.UtcNow<deadline) Thread.Sleep(200);
 if(Active(j)>0) throw new InvalidOperationException("Residual processes did not exit.");
 } else {
 Console.WriteLine("Residual job processes: "+Active(j)+". Waiting for safe natural exit; no forced termination.");
 while(Active(j)>0) Thread.Sleep(2000);
 }
 }
 Console.WriteLine("EcoClose: 0 managed processes.");
 } finally {
 if(!resumed && p.process!=IntPtr.Zero) TerminateProcess(p.process,1);
 if(p.thread!=IntPtr.Zero) CloseHandle(p.thread);
 if(p.process!=IntPtr.Zero) CloseHandle(p.process);
 CloseHandle(j);
 }
 }
 }
}
'@
}
[EcoClose.Session]::Run($Exe,$GraceSeconds,[bool]$CloseResidual)

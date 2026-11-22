<#
  System-wide trace audit.

  A kernel anti-cheat does not only look inside the game process: its service
  enumerates every process, window, loaded module and a pile of well-known paths
  on the machine. This script does the same enumeration so you can see what a
  scanner would see before you run anything protected.

  Read-only. Nothing is stopped, deleted or modified.

  Usage:
    powershell -File util\ac_harden\ac_scan.ps1
    powershell -File util\ac_harden\ac_scan.ps1 -Deep      # also walk %TEMP%/%APPDATA%
    powershell -File util\ac_harden\ac_scan.ps1 -Json out.json
#>
[CmdletBinding()]
param(
  [switch] $Deep,
  [string] $Json,

  # substrings matched case-insensitively against process names, window titles,
  # module names, paths and registry keys
  [string[]] $Deny = @(
    'renderdoc', 'qrenderdoc', 'rdhelper', 'qgraphhelper', 'graphhelper',
    'rdhelpershim', 'renderdoccmd'
  )
)

$ErrorActionPreference = 'Continue'

function Test-Denied {
  param([string] $text)
  if([string]::IsNullOrWhiteSpace($text)) { return $false }
  $lower = $text.ToLowerInvariant()
  foreach($d in $Deny)
  {
    if($lower.Contains($d.ToLowerInvariant())) { return $true }
  }
  return $false
}

$report = [ordered]@{
  scannedAt = (Get-Date).ToString('s')
  processes = @()
  windows   = @()
  modules   = @()
  files     = @()
  registry  = @()
  drivers   = @()
}

Write-Host '== processes ==' -ForegroundColor Cyan
foreach($p in Get-Process -ErrorAction SilentlyContinue)
{
  if(Test-Denied $p.ProcessName)
  {
    $entry = [ordered]@{ name = $p.ProcessName; pid = $p.Id; path = $p.Path }
    $report.processes += $entry
    Write-Host ("  {0} (pid {1}) {2}" -f $entry.name, $entry.pid, $entry.path) -ForegroundColor Yellow
  }
}

Write-Host '== window titles ==' -ForegroundColor Cyan
Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class AcScanWin {
  public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr p);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  public static List<string> Get() {
    var list = new List<string>();
    EnumWindows((h, p) => {
      if(!IsWindowVisible(h)) return true;
      var sb = new StringBuilder(512);
      GetWindowTextW(h, sb, 512);
      if(sb.Length > 0) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        list.Add(pid + "|" + sb.ToString());
      }
      return true;
    }, IntPtr.Zero);
    return list;
  }
}
"@
$windows = [AcScanWin]::Get()
foreach($w in $windows)
{
  $parts = $w.Split('|', 2)
  if($parts.Length -lt 2) { continue }
  if(Test-Denied $parts[1])
  {
    $entry = [ordered]@{ pid = $parts[0]; title = $parts[1] }
    $report.windows += $entry
    Write-Host ("  pid {0}: {1}" -f $entry.pid, $entry.title) -ForegroundColor Yellow
  }
}

Write-Host '== loaded modules ==' -ForegroundColor Cyan
foreach($p in Get-Process -ErrorAction SilentlyContinue)
{
  try
  {
    foreach($m in $p.Modules)
    {
      if(Test-Denied $m.ModuleName -or (Test-Denied $m.FileName))
      {
        $entry = [ordered]@{ process = $p.ProcessName; module = $m.ModuleName; path = $m.FileName }
        $report.modules += $entry
        Write-Host ("  {0} <- {1}" -f $p.ProcessName, $m.FileName) -ForegroundColor Yellow
      }
    }
  }
  catch { }
}

Write-Host '== well-known paths ==' -ForegroundColor Cyan
$roots = @($env:TEMP, $env:APPDATA, $env:LOCALAPPDATA, [Environment]::GetFolderPath('Desktop'))
$namePatterns = @('RenderDoc*', 'rdhelper*', 'qgraphhelper*', 'qrenderdoc*', 'syshelper*', '*.rdc')
foreach($root in $roots)
{
  if(-not (Test-Path -LiteralPath $root)) { continue }
  foreach($pat in $namePatterns)
  {
    $items = if($Deep)
    {
      Get-ChildItem -LiteralPath $root -Filter $pat -Recurse -Force -ErrorAction SilentlyContinue
    }
    else
    {
      Get-ChildItem -LiteralPath $root -Filter $pat -Force -ErrorAction SilentlyContinue
    }

    foreach($i in $items)
    {
      $entry = [ordered]@{ path = $i.FullName; size = $i.Length; modified = $i.LastWriteTime }
      $report.files += $entry
      Write-Host ("  {0}  ({1} bytes)" -f $entry.path, $entry.size) -ForegroundColor Yellow
    }
  }
}

Write-Host '== registry ==' -ForegroundColor Cyan
$keys = @(
  'HKCR:\RenderDoc.RDCCapture.1',
  'HKCR:\.rdc',
  'HKCU:\Software\RenderDoc',
  'HKCU:\Software\qrenderdoc',
  'HKCU:\Software\qgraphhelper'
)
foreach($k in $keys)
{
  if(Test-Path -LiteralPath $k -ErrorAction SilentlyContinue)
  {
    $report.registry += $k
    Write-Host ("  {0}" -f $k) -ForegroundColor Yellow
  }
}

Write-Host '== anti-cheat drivers (informational) ==' -ForegroundColor Cyan
foreach($drv in @('ACE-BASE', 'ACE-GAME', 'ACE-BOOT', 'mhyprot2', 'mhyprot3', 'EasyAntiCheat'))
{
  $svc = Get-Service -Name $drv -ErrorAction SilentlyContinue
  if($svc)
  {
    $entry = [ordered]@{ name = $svc.Name; status = "$($svc.Status)" }
    $report.drivers += $entry
    Write-Host ("  {0}: {1}" -f $svc.Name, $svc.Status) -ForegroundColor Magenta
  }
}

$hits = $report.processes.Count + $report.windows.Count + $report.modules.Count +
        $report.files.Count + $report.registry.Count

Write-Host ''
if($hits -gt 0)
{
  Write-Host ("{0} trace(s) visible to a system scan" -f $hits) -ForegroundColor Yellow
}
else
{
  Write-Host 'no traces visible to a system scan' -ForegroundColor Green
}

if($Json)
{
  $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $Json -Encoding UTF8
  Write-Host ("report written to {0}" -f $Json)
}

exit $(if($hits -gt 0) { 1 } else { 0 })

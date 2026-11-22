<#
  Scan built binaries for strings that identify the tool.

  Matching is CASE-SENSITIVE on purpose:
    - lowercase 'renderdoc' / mixed 'RenderDoc' are identity leaks and fail the run
    - uppercase 'RENDERDOC' is the exported ABI (RENDERDOC_GetAPI and friends)
      that the CLI, the GUI and any host application resolve by name, so it is
      reported as informational only
    - the Vulkan layer names are reported separately: they only matter for a
      Vulkan target, and scrubbing them breaks Vulkan capture

  Exit code 0 = no leaks, 1 = leaks found, 2 = bad usage.

  Usage:
    powershell -File util\ac_harden\scan_strings.ps1 -Path x64\Release
    powershell -File util\ac_harden\scan_strings.ps1 -Path x64\Release\syshelper.dll
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string[]] $Path,

  # case-sensitive substrings that must not appear in a shipped binary
  [string[]] $Deny = @(
    'renderdoc', 'RenderDoc', 'qrenderdoc', 'qRenderDoc',
    'baldurk', 'Baldur', 'github.com/baldurk',
    ':\Github-WebProject\', ':/Github-WebProject/'
  ),

  # reported but not failing
  [string[]] $Info = @(
    'RENDERDOC', 'VK_LAYER_RENDERDOC', 'vulkan_renderdoc_capture', 'vk_layer_renderdoc',
    'renderdoc.org'
  ),

  [int] $ChunkSize = 8MB,
  [switch] $ListFiles
)

$ErrorActionPreference = 'Stop'

function Resolve-InputFiles {
  param([string[]] $input_)

  $files = New-Object System.Collections.Generic.List[string]
  foreach($p in $input_)
  {
    if(Test-Path -LiteralPath $p -PathType Container)
    {
      Get-ChildItem -LiteralPath $p -Recurse -File |
        Where-Object { $_.Extension -in @('.dll', '.exe', '.sys', '.so') } |
        ForEach-Object { $files.Add($_.FullName) }
    }
    elseif(Test-Path -LiteralPath $p -PathType Leaf)
    {
      $files.Add((Resolve-Path -LiteralPath $p).Path)
    }
    else
    {
      Write-Error "not found: $p"
    }
  }
  return $files
}

function Count-ByteSequence {
  param([byte[]] $haystack, [byte[]] $needle)

  $count = 0
  if($needle.Length -eq 0 -or $haystack.Length -lt $needle.Length) { return 0 }

  $limit = $haystack.Length - $needle.Length
  $i = 0
  while($i -le $limit)
  {
    $idx = [Array]::IndexOf($haystack, $needle[0], $i)
    if($idx -lt 0 -or $idx -gt $limit) { break }

    $match = $true
    for($k = 1; $k -lt $needle.Length; $k++)
    {
      if($haystack[$idx + $k] -ne $needle[$k]) { $match = $false; break }
    }

    if($match) { $count++; $i = $idx + $needle.Length } else { $i = $idx + 1 }
  }

  return $count
}

function Get-BinaryHits {
  param([string] $file, [string[]] $tokens)

  # case-sensitive dictionaries: 'renderdoc' and 'RENDERDOC' must stay distinct
  $hits = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([System.StringComparer]::Ordinal)
  $needles = New-Object 'System.Collections.Generic.Dictionary[string,byte[]]' ([System.StringComparer]::Ordinal)

  $maxLen = 1
  foreach($t in $tokens)
  {
    if([string]::IsNullOrEmpty($t)) { continue }
    $b = [System.Text.Encoding]::ASCII.GetBytes($t)
    $hits[$t] = 0
    $needles[$t] = $b
    if($b.Length -gt $maxLen) { $maxLen = $b.Length }
  }

  $fs = [System.IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
  try
  {
    $buffer = New-Object byte[] $ChunkSize
    $carry = New-Object byte[] 0

    while($true)
    {
      $read = $fs.Read($buffer, 0, $buffer.Length)
      if($read -le 0) { break }

      $segment = New-Object byte[] ($carry.Length + $read)
      [Array]::Copy($carry, 0, $segment, 0, $carry.Length)
      [Array]::Copy($buffer, 0, $segment, $carry.Length, $read)

      foreach($t in $needles.Keys)
      {
        $n = Count-ByteSequence -haystack $segment -needle $needles[$t]
        if($n -gt 0) { $hits[$t] = $hits[$t] + $n }
      }

      $keep = [Math]::Min($maxLen - 1, $segment.Length)
      $carry = New-Object byte[] $keep
      [Array]::Copy($segment, $segment.Length - $keep, $carry, 0, $keep)
    }
  }
  finally
  {
    $fs.Dispose()
  }

  return $hits
}

$files = Resolve-InputFiles -input_ $Path
if($files.Count -eq 0)
{
  Write-Error 'no binaries found'
  exit 2
}

$leaks = 0

foreach($f in $files)
{
  $denyHits = Get-BinaryHits -file $f -tokens $Deny
  $infoHits = Get-BinaryHits -file $f -tokens $Info

  $gotDeny = @($denyHits.Keys | Where-Object { $denyHits[$_] -gt 0 })
  $gotInfo = @($infoHits.Keys | Where-Object { $infoHits[$_] -gt 0 })

  if($gotDeny.Count -eq 0)
  {
    if($ListFiles) { Write-Host ("LEAK-FREE  {0}" -f $f) -ForegroundColor Green }
  }
  else
  {
    Write-Host ("LEAK       {0}" -f $f) -ForegroundColor Yellow
    foreach($k in $gotDeny)
    {
      Write-Host ("           {0} x{1}" -f $k, $denyHits[$k]) -ForegroundColor Yellow
    }
  }

  foreach($k in $gotInfo)
  {
    Write-Host ("           [info] {0} x{1}" -f $k, $infoHits[$k]) -ForegroundColor DarkGray
  }

  $leaks += $gotDeny.Count
}

Write-Host ''
if($leaks -gt 0)
{
  Write-Host ("{0} leaking token(s) across {1} file(s)." -f $leaks, $files.Count) -ForegroundColor Yellow
  Write-Host 'Run util\ac_harden\scrub_strings.ps1, or rebuild with /p:RD_BRAND=...' -ForegroundColor Yellow
  exit 1
}

Write-Host ("leak-free: {0} file(s) scanned" -f $files.Count) -ForegroundColor Green
exit 0

<#
  Post-build step for the hardened profile.

  Runs after the link of the capture DLL / CLI / GUI and does the two things the
  compiler cannot do for us:

    1. overwrite leftover identity strings in the binary (source paths baked in
       by __FILE__, upstream project name in messages, author name)
    2. fail the build if anything identifying is left

  Usage (wired from the build, or by hand after a build):
    powershell -File util\ac_harden\postbuild.ps1
    powershell -File util\ac_harden\postbuild.ps1 -Path x64\Release\syshelper.dll
    powershell -File util\ac_harden\postbuild.ps1 -NoScrub     # only report
#>
[CmdletBinding()]
param(
  [string] $Path = (Join-Path $PSScriptRoot '..\..\x64\Release'),
  [string[]] $Include = @('syshelper*', 'rdhelper*'),
  [switch] $NoScrub,
  [switch] $StripRichHeader
)

$ErrorActionPreference = 'Stop'

function Get-TargetBinaries {
  param([string] $root, [string[]] $patterns)

  if(Test-Path -LiteralPath $root -PathType Leaf)
  {
    return @((Resolve-Path -LiteralPath $root).Path)
  }

  $found = New-Object System.Collections.Generic.List[string]
  foreach($pat in $patterns)
  {
    Get-ChildItem -LiteralPath $root -Filter $pat -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Extension -in @('.dll', '.exe') } |
      ForEach-Object { $found.Add($_.FullName) }
  }

  return $found
}

# Zero the Rich header: it carries the compiler build number and, combined with
# the rest of the toolchain metadata, fingerprints the exact build environment.
function Clear-RichHeader {
  param([string] $file)

  $bytes = [System.IO.File]::ReadAllBytes($file)
  if($bytes.Length -lt 0x100) { return $false }

  $e_lfanew = [BitConverter]::ToInt32($bytes, 0x3C)
  if($e_lfanew -le 0 -or $e_lfanew -ge $bytes.Length - 4) { return $false }

  # look for the 'Rich' marker, then walk back to the start-of-block marker
  $richIdx = -1
  for($i = 0x40; $i -lt $e_lfanew - 8; $i++)
  {
    if($bytes[$i] -eq 0x52 -and $bytes[$i+1] -eq 0x69 -and $bytes[$i+2] -eq 0x63 -and $bytes[$i+3] -eq 0x68)
    {
      $richIdx = $i
      break
    }
  }

  if($richIdx -lt 0) { return $false }

  # the 4 bytes after 'Rich' are the XOR key the entries are encoded with, so
  # the block start can be recovered even when the literal 'DanS' marker has
  # already been scrambled by the linker
  $key = [BitConverter]::ToUInt32($bytes, $richIdx + 4)
  $dansIdx = -1

  for($i = $richIdx - 4; $i -ge 0x40; $i -= 4)
  {
    $val = [BitConverter]::ToUInt32($bytes, $i) -bxor $key
    if($val -eq 0x536E6144)    # 'DanS'
    {
      $dansIdx = $i
      break
    }

    # NOTE: no early exit on a zero value - the block is padded with
    # key^0 dwords between the marker and the first real entry.
  }

  if($dansIdx -lt 0) { return $false }

  for($i = $dansIdx; $i -lt $richIdx + 4; $i++) { $bytes[$i] = 0 }

  [System.IO.File]::WriteAllBytes($file, $bytes)
  return $true
}

$targets = Get-TargetBinaries -root $Path -patterns $Include
if($targets.Count -eq 0)
{
  Write-Host "no binaries matched under $Path" -ForegroundColor Yellow
  exit 1
}

Write-Host ("postbuild: {0} binarie(s)" -f $targets.Count)

if($StripRichHeader)
{
  foreach($t in $targets)
  {
    if(Clear-RichHeader -file $t) { Write-Host ("  rich header cleared: {0}" -f (Split-Path $t -Leaf)) }
  }
}

if(-not $NoScrub)
{
  & (Join-Path $PSScriptRoot 'scrub_strings.ps1') -Path $targets
  if($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null)
  {
    Write-Host 'scrub step failed' -ForegroundColor Yellow
  }
}

& (Join-Path $PSScriptRoot 'scan_strings.ps1') -Path $targets
exit $LASTEXITCODE

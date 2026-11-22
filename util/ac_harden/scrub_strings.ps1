<#
  Overwrite identifying strings inside a built binary, in place.

  The hardened profile suppresses the artefacts (no log file, no crash dumps, no
  network), but the codebase still carries string literals from its upstream:
  source paths baked in by __FILE__, the upstream project name in assorted
  messages, the author name. A string scan of the module finds those instantly,
  so they get patched to filler of the same length. Length is preserved, so
  offsets, relocations and the PE layout are untouched.

  What is deliberately NOT touched:
    * RENDERDOC_* uppercase symbol names - they are the exported ABI that the
      CLI, the GUI and any host application resolve with GetProcAddress.
      Lowercase 'renderdoc' is scrubbed, uppercase 'RENDERDOC' is not.

  Usage:
    powershell -File util\ac_harden\scrub_strings.ps1 -Path x64\Release\syshelper.dll
    powershell -File util\ac_harden\scrub_strings.ps1 -Path x64\Release -WhatIf
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string[]] $Path,

  # exact byte sequences to overwrite. Case matters: 'renderdoc' here does not
  # match 'RENDERDOC_GetAPI'.
  [string[]] $Needles = @(
    'renderdoc', 'RenderDoc', 'qrenderdoc', 'qRenderDoc',
    'baldurk', 'Baldur',
    ':\Github-WebProject\', ':/Github-WebProject/'
  ),

  # byte to fill with, must not be 0 so the string stays a valid C string
  [byte] $Fill = 0x78,

  [int] $ChunkSize = 8MB,

  [switch] $WhatIf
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
        Where-Object { $_.Extension -in @('.dll', '.exe', '.sys') } |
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

$files = Resolve-InputFiles -input_ $Path
$patterns = @()
foreach($n in $Needles) { $patterns += ,([System.Text.Encoding]::ASCII.GetBytes($n)) }

$grandTotal = 0

foreach($file in $files)
{
  $count = 0

  $mode = if($WhatIf) { 'Open' } else { 'Open' }
  $access = if($WhatIf) { 'Read' } else { 'ReadWrite' }

  $fs = [System.IO.File]::Open($file, $mode, $access, 'ReadWrite')
  try
  {
    $buffer = New-Object byte[] $ChunkSize
    $maxNeedle = ($patterns | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum
    $carry = New-Object byte[] 0

    while($true)
    {
      $read = $fs.Read($buffer, 0, $buffer.Length)
      if($read -le 0) { break }

      $segment = New-Object byte[] ($carry.Length + $read)
      [Array]::Copy($carry, 0, $segment, 0, $carry.Length)
      [Array]::Copy($buffer, 0, $segment, $carry.Length, $read)

      $segmentStart = $fs.Position - $read - $carry.Length
      $dirty = $false

      foreach($needle in $patterns)
      {
        $limit = $segment.Length - $needle.Length
        $i = 0
        while($i -le $limit)
        {
          $idx = [Array]::IndexOf($segment, $needle[0], $i)
          if($idx -lt 0 -or $idx -gt $limit) { break }

          $match = $true
          for($k = 1; $k -lt $needle.Length; $k++)
          {
            if($segment[$idx + $k] -ne $needle[$k]) { $match = $false; break }
          }

          if($match)
          {
            for($k = 0; $k -lt $needle.Length; $k++) { $segment[$idx + $k] = $Fill }
            $count++
            $dirty = $true
            $i = $idx + $needle.Length
          }
          else
          {
            $i = $idx + 1
          }
        }
      }

      if($dirty -and -not $WhatIf)
      {
        $fs.Position = $segmentStart
        $fs.Write($segment, 0, $segment.Length)
        $fs.Flush()
        $fs.Position = $segmentStart + $segment.Length
      }

      $keep = [Math]::Min($maxNeedle - 1, $segment.Length)
      $carry = New-Object byte[] $keep
      [Array]::Copy($segment, $segment.Length - $keep, $carry, 0, $keep)
    }
  }
  finally
  {
    $fs.Dispose()
  }

  if($count -gt 0)
  {
    $verb = if($WhatIf) { 'would scrub' } else { 'scrubbed' }
    Write-Host ("{0} {1} occurrence(s) in {2}" -f $verb, $count, $file) -ForegroundColor Yellow
    $grandTotal += $count
  }
}

if($grandTotal -eq 0)
{
  Write-Host ("nothing to scrub in {0} file(s)" -f $files.Count) -ForegroundColor Green
}
elseif($WhatIf)
{
  Write-Host ("{0} occurrence(s) across {1} file(s) - re-run without -WhatIf to patch" -f $grandTotal, $files.Count)
}
else
{
  Write-Host ("scrubbed {0} occurrence(s) across {1} file(s)" -f $grandTotal, $files.Count) -ForegroundColor Green
}

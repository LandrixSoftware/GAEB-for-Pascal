<#
.SYNOPSIS
  Builds and runs the GAEB-for-Pascal test runner with one or more local toolchains.

.DESCRIPTION
  Every toolchain writes to build/<toolchain>/ so compiled units never mix.
  Compiler warnings, hints and notes that point into a source file (own code
  or the LandrixXml submodule) count as failures (target: zero on all
  compilers). Exit code 0 = everything green.

  Requires the submodule: git submodule update --init

  Toolchain names:
    fpc322-linux fpc324-linux fpc331-linux   FPC under WSL (aarch64-linux)
    fpc322-win32 fpc322-win64 fpc331-winarm  FPC on Windows
    d6 d7                                    Delphi 6 / Delphi 7 (Win32)
    d13-win32 d13-win64                      Delphi 13
    d13-osxarm64                             Delphi 13 macOS ARM64 (LLVM back end),
                                             compile only: every unit under source/,
                                             tests/ and external/landrix-xml/source
                                             is compiled, nothing is linked or run,
                                             because the macOS SDK is not imported
    mac                                      FPC 3.2.4 on the Mac via SSH
    x86                                      runs the Win32 runners built before
                                             (d6, d6-checked, d7, fpc322-win32) and
                                             the examples of d6, d7 and fpc322-win32
                                             on real x86 hardware (SSH alias
                                             ai-rtx5090): x87 results are not
                                             reliable in the x86 emulator here
  Append "-checked" to any local toolchain (e.g. fpc322-linux-checked,
  d6-checked) to build with overflow and range checking, as consuming
  projects may do in debug builds.
  Sets: min (fpc322-linux, fpc322-linux-checked, d6, d13-win32),
        dev (before every commit: fpc322-win64, fpc322-win32,
        fpc322-linux-checked, d6, d13-win32, d13-win64),
        all (before a release: everything above plus fpc324-linux,
        fpc331-linux, fpc331-winarm, d6-checked, d7, d13-win64-checked,
        d13-osxarm64, mac and x86 at the end).
  With x86 in the list, d7 and its examples are only built here: the x86
  emulator of this ARM machine computes some x87 results wrongly, they run
  on x86. x86 copies only the test data of HEAD (git archive), so the tests that need
  tests/data/local/ or Specification/ skip there, and -Full has no effect.

  Examples: after the tests, every example of the list $Examples
  (examples/<Name>/<Name>.dpr) is compiled into build/<toolchain>/examples/
  (reusing the compiled units) and run there in a fixed order with fixed
  arguments; a build error, a diagnostic or an exit code other than 0 fails
  the toolchain. Not for mac, d13-osxarm64 and the -checked variants, not
  with -NoRun, and only for the default program.

.EXAMPLE
  ./tools/build.ps1                 # minimum set
  ./tools/build.ps1 dev             # before every commit
  ./tools/build.ps1 fpc322-win64,d6 # while working
  ./tools/build.ps1 all             # before a release
  ./tools/build.ps1 d6,d7 -NoRun
  ./tools/build.ps1 fpc322-linux -Full   # local tests over tests/data/local-full/
#>
param(
  [string[]]$Toolchains = @('min'),
  [string]$Program = 'tests/LandrixGaebTests.dpr',
  [switch]$NoRun,
  [switch]$Full,
  [switch]$AllowWarnings
)

$ErrorActionPreference = 'Stop'
# -Full: the local tests use tests/data/local-full/ (complete corpus).
[string[]]$RunArgs = if ($Full) { @('-full') } else { @() }
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$Delphi6  = 'D:\Projekte\Borland\Delphi6'
$Delphi7  = 'D:\Projekte\Borland\Delphi7'
$Delphi13 = 'C:\Program Files (x86)\Embarcadero\Studio\37.0'
$LocalBin = Join-Path $env:USERPROFILE '.local\bin'
$X86Host = 'ai-rtx5090'
$X86Runners = @('d6', 'd6-checked', 'd7', 'fpc322-win32')
$MacRunner = Join-Path $env:USERPROFILE '.local\share\remote-toolchains\macos-fpc\Run-PascalProgram.ps1'

# Unit and include search paths, relative to the repository root.
$XmlSource = 'external/landrix-xml/source'
$UnitDirs = @('source', $XmlSource, 'tests')
$IncDirs = @('source', $XmlSource)

if (-not (Test-Path "$XmlSource/LandrixXmlBase.pas")) {
  Write-Host "Submodule missing: run 'git submodule update --init'" -ForegroundColor Red
  exit 1
}

$Sets = @{
  'min' = @('fpc322-linux', 'fpc322-linux-checked', 'd6', 'd13-win32')
  'dev' = @('fpc322-win64', 'fpc322-win32', 'fpc322-linux-checked', 'd6', 'd13-win32', 'd13-win64')
  'all' = @('fpc322-linux', 'fpc322-linux-checked', 'fpc324-linux', 'fpc331-linux',
            'fpc322-win32', 'fpc322-win64', 'fpc331-winarm',
            'd6', 'd6-checked', 'd7', 'd13-win32', 'd13-win64', 'd13-win64-checked',
            'd13-osxarm64', 'mac', 'x86')
}

$expanded = @()
foreach ($t in ($Toolchains -join ',').Split(',')) {
  $t = $t.Trim()
  if ($t -eq '') { continue }
  if ($Sets.ContainsKey($t)) { $expanded += $Sets[$t] } else { $expanded += $t }
}

$Program = $Program -replace '\\', '/'
$ProgramName = [IO.Path]::GetFileNameWithoutExtension($Program)
$WslRoot = '/mnt/' + $Root.Substring(0, 1).ToLower() + ($Root.Substring(2) -replace '\\', '/')

$FpcPaths = @($UnitDirs | ForEach-Object { "-Fu$_" }) + @($IncDirs | ForEach-Object { "-Fi$_" })
$DccUnits = ($UnitDirs | ForEach-Object { $_ -replace '/', '\' }) -join ';'
$DccIncs = ($IncDirs | ForEach-Object { $_ -replace '/', '\' }) -join ';'

function Count-OwnDiagnostics([string[]]$Lines) {
  # Delphi: file.pas(12) Warning: ...   FPC: file.pas(12,5) Warning: ...
  # Language-independent (the local Delphi 13 prints "Warnung"/"Hinweis"):
  # every compiler line pointing into a source file is a diagnostic. Errors
  # already fail through the exit code.
  $own = $Lines | Where-Object {
    $_ -match '\.(pas|inc|dpr|lpr)\(\d+(,\d+)?\)'
  }
  return @($own)
}

# Examples in run order with their arguments (run in build/<toolchain>/examples/);
# later ones read what WriteBoQ wrote; the process files are synthetic test data.
$ProcessData = '../../../tests/data/process'
$LegacyData = '../../../tests/data/legacy-formats'
$Examples = @(
  @{ Name = 'WriteBoQ';    Args = @('.') },
  @{ Name = 'ReadBoQ';     Args = @('request.x83') },
  @{ Name = 'CreateBid';   Args = @('request.x83', 'bid.x84') },
  @{ Name = 'CheckGaeb';   Args = @('request.x83', 'bid.x84') },
  @{ Name = 'CheckGaeb';   Args = @('request.x83') },
  @{ Name = 'CheckGaeb';   Args = @('-convert=3.3', '../../../tests/data/version3x/v31-2009-12.x83') },
  @{ Name = 'ConvertGaeb'; Args = @('request.x83', 'request-3.2.x83', '3.2') },
  @{ Name = 'BidToAward';  Args = @("$ProcessData/request.x83", "$ProcessData/bid.x84", 'award.x86') },
  @{ Name = 'BidToAward';  Args = @('request.x83', 'bid.x84', 'award-own.x86') },
  @{ Name = 'LegacyToXml'; Args = @("$LegacyData/request.d83", 'request-d83.x83') },
  @{ Name = 'LegacyToXml'; Args = @("$LegacyData/bid.d84", 'bid-d84.x84', "$LegacyData/request.d83") },
  @{ Name = 'LegacyToXml'; Args = @("$LegacyData/request.p83", 'request-p83.x83') }
)

# Compiles and runs the examples with one toolchain (with -CompileOnly the
# examples are only compiled, for the x86 toolchain); returns the number of
# failures and adds the compiler diagnostics to $Result.Diag.
function Invoke-Examples([string]$Name, [string]$Base, $Result, [bool]$CompileOnly = $false) {
  $out = "build/$Name"
  $exOut = "$out/examples"
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $exOut
  New-Item -ItemType Directory -Force $exOut | Out-Null
  $failed = 0
  # an example listed twice (other arguments) is compiled once: a second
  # compile can find its executable still held by the virus scanner
  $compiled = @{}
  foreach ($ex in $Examples) {
    $dpr = "examples/$($ex.Name)/$($ex.Name).dpr"
    if (-not (Test-Path $dpr)) {
      Write-Host "FAIL example $($ex.Name): $dpr missing" -ForegroundColor Red
      $failed++
      continue
    }
    $runCmd = $null
    if ($compiled.ContainsKey($ex.Name)) {
      if ($Base -match '^fpc\d+-linux$') {
        $argText = ($ex.Args | ForEach-Object { "'$_'" }) -join ' '
        $runCmd = { & wsl.exe -e bash -lc "cd '$WslRoot/$exOut' && './$($ex.Name)' $argText" }
      }
    } else {
    switch -Regex ($Base) {
      '^fpc(\d+)-linux$' {
        $fpc = "~/.local/bin/fpc$($Matches[1])"
        $log = & wsl.exe -e bash -lc "cd '$WslRoot' && $fpc -vewnhi $($FpcPaths -join ' ') -FU$out -FE$exOut '$dpr' 2>&1"
        $code = $LASTEXITCODE
        $argText = ($ex.Args | ForEach-Object { "'$_'" }) -join ' '
        $runCmd = { & wsl.exe -e bash -lc "cd '$WslRoot/$exOut' && './$($ex.Name)' $argText" }
      }
      '^fpc\d+-win(32|64|arm)$' {
        $log = & (Join-Path $LocalBin "$Base.cmd") -vewnhi @FpcPaths "-FU$out" "-FE$exOut" $dpr 2>&1
        $code = $LASTEXITCODE
      }
      '^d(6|7)$' {
        $d = if ($Matches[1] -eq '6') { $Delphi6 } else { $Delphi7 }
        $winOut = (Resolve-Path $out).Path
        $log = & "$d\Bin\dcc32.exe" -Q -W -H "-U$d\Lib;$winOut;$DccUnits" "-I$DccIncs" "-N$winOut" "-E$winOut\examples" ($dpr -replace '/', '\') 2>&1
        $code = $LASTEXITCODE
      }
      '^d13-win(32|64)$' {
        $bits = $Matches[1]
        $dcc = if ($bits -eq '32') { 'dcc32.exe' } else { 'dcc64.exe' }
        $log = & "$Delphi13\bin\$dcc" -Q -W -H '-NSSystem;System.Win;Winapi' "-U$Delphi13\lib\win$bits\release;$out;$DccUnits" "-I$DccIncs" "-NU$out" "-E$exOut" $dpr 2>&1
        $code = $LASTEXITCODE
      }
      default { return 0 }
    }
    $log = @($log | ForEach-Object { "$_" })
    $log | Set-Content -Encoding utf8 "$exOut/$($ex.Name).build.log"
    $diag = Count-OwnDiagnostics $log
    $Result.Diag += $diag.Count
    $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    if ($code -ne 0) {
      $log | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
      Write-Host "FAIL example $($ex.Name): build" -ForegroundColor Red
      $failed++
      continue
    }
    $compiled[$ex.Name] = $true
    }
    if ($CompileOnly) { continue }
    if ($runCmd) {
      $runLog = & $runCmd 2>&1
    } else {
      Push-Location $exOut
      try { $runLog = & ".\$($ex.Name).exe" @($ex.Args) 2>&1 } finally { Pop-Location }
    }
    $runCode = $LASTEXITCODE
    @($runLog | ForEach-Object { "$_" }) | Set-Content -Encoding utf8 "$exOut/$($ex.Name).run.log"
    if ($runCode -ne 0) {
      $runLog | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
      Write-Host "FAIL example $($ex.Name): exit code $runCode" -ForegroundColor Red
      $failed++
    }
  }
  if ($CompileOnly) { Write-Host "  examples: compiled only, $failed failure(s)" }
  else { Write-Host "  examples: $failed failure(s)" }
  return $failed
}

function Invoke-Toolchain([string]$Name) {
  $out = "build/$Name"
  New-Item -ItemType Directory -Force $out | Out-Null
  $exe = $null
  $log = @()
  $runCmd = $null
  $Base = $Name -replace '-checked$', ''
  $Checked = $Base -ne $Name
  $fpcChecks = if ($Checked) { @('-Co', '-Cr') } else { @() }
  $dccChecks = if ($Checked) { @('-$Q+', '-$R+') } else { @() }

  switch -Regex ($Base) {
    '^fpc(\d+)-linux$' {
      $fpc = "~/.local/bin/fpc$($Matches[1])"
      $cmd = "cd '$WslRoot' && $fpc -B -vewnhi $($fpcChecks -join ' ') $($FpcPaths -join ' ') -FU$out -FE$out '$Program' 2>&1"
      $log = & wsl.exe -e bash -lc $cmd
      $code = $LASTEXITCODE
      $runCmd = { & wsl.exe -e bash -lc "cd '$WslRoot' && './build/$Name/$ProgramName' '$WslRoot' $($RunArgs -join ' ')" }
    }
    '^fpc\d+-win(32|64|arm)$' {
      $wrapper = Join-Path $LocalBin "$Base.cmd"
      $log = & $wrapper -B -vewnhi @fpcChecks @FpcPaths "-FU$out" "-FE$out" $Program 2>&1
      $code = $LASTEXITCODE
      $exe = "$out/$ProgramName.exe"
    }
    '^d(6|7)$' {
      $d = if ($Matches[1] -eq '6') { $Delphi6 } else { $Delphi7 }
      # dcc32 of Delphi 6/7 ignores a relative -N and writes the DCUs next to
      # the sources, so pass the absolute path.
      $winOut = (Resolve-Path $out).Path
      $log = & "$d\Bin\dcc32.exe" -B -Q -W -H @dccChecks "-U$d\Lib;$DccUnits" "-I$DccIncs" "-N$winOut" "-E$winOut" ($Program -replace '/', '\') 2>&1
      $code = $LASTEXITCODE
      $exe = "$out/$ProgramName.exe"
    }
    '^d13-win(32|64)$' {
      $bits = $Matches[1]
      $dcc = if ($bits -eq '32') { 'dcc32.exe' } else { 'dcc64.exe' }
      $log = & "$Delphi13\bin\$dcc" -B -Q -W -H @dccChecks '-NSSystem;System.Win;Winapi' "-U$Delphi13\lib\win$bits\release;$DccUnits" "-I$DccIncs" "-NU$out" "-E$out" $Program 2>&1
      $code = $LASTEXITCODE
      $exe = "$out/$ProgramName.exe"
    }
    '^d13-osxarm64$' {
      # Compile only: linking needs the macOS SDK (imported through PAServer),
      # which is not set up.
      $code = 0
      $log = @()
      $units = @(Get-ChildItem source -Filter *.pas | Sort-Object Name) +
               @(Get-ChildItem tests -Filter *.pas | Sort-Object Name) +
               @(Get-ChildItem $XmlSource -Filter *.pas | Sort-Object Name)
      foreach ($unit in $units) {
        $log += & "$Delphi13\bin\dccosxarm64.exe" -B -Q -W -H @dccChecks '-NSSystem' "-U$Delphi13\lib\osxarm64\release;$DccUnits" "-I$DccIncs" "-NU$out" $unit.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { $code = $LASTEXITCODE }
      }
      $log = @($log | ForEach-Object { "$_" })
      $log | Set-Content -Encoding utf8 "$out/build.log"
      $diag = Count-OwnDiagnostics $log
      if ($code -ne 0) {
        $log | Where-Object { $_ -match 'Fehler|Error|Schwerwiegend|Fatal' } | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
      } else {
        $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        Write-Host '  compiled only (not linked, tests not run)'
      }
      return @{ Name = $Name; Build = $code; Diag = $diag.Count; Run = $null; Log = $log }
    }
    '^mac$' {
      if (-not (Test-Path $MacRunner)) { throw "Mac runner not found: $MacRunner" }
      $log = & $MacRunner -Repository $Root -Program $Program -UnitPath $UnitDirs -NoRun:$NoRun 2>&1
      $code = $LASTEXITCODE
      $log = @($log | ForEach-Object { "$_" })
      $log | Set-Content -Encoding utf8 "$out/build.log"
      Count-OwnDiagnostics $log | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
      $log | Where-Object { $_ -match 'test\(s\)|^FAIL|^ERROR|Fatal|Error:' } | ForEach-Object { Write-Host $_ }
      return @{ Name = $Name; Build = $code; Diag = (Count-OwnDiagnostics $log).Count; Run = $code; Log = $log }
    }
    '^x86$' {
      # The runners and examples built before (in this call or an earlier
      # one) and the test data of HEAD (git archive, so never tests/data/local*
      # or uncommitted changes) go into a fresh folder on the x86 machine; the
      # folder is removed afterwards.
      if ($NoRun) { return @{ Name = $Name; Build = 0; Diag = 0; Run = $null; Log = @() } }
      if ($ProgramName -match '[^A-Za-z0-9_.-]') { throw "x86: the program name '$ProgramName' needs quoting on the remote side" }
      $withExamples = $Program -eq 'tests/LandrixGaebTests.dpr'
      $exNames = @($Examples | ForEach-Object { $_.Name } | Select-Object -Unique)
      $files = @()
      foreach ($r in $X86Runners) {
        $f = "build/$r/$ProgramName.exe"
        if (-not (Test-Path $f)) { throw "$f missing: build $r first" }
        $files += $f
        if ($withExamples -and $r -notlike '*-checked') {
          foreach ($e in $exNames) {
            $f = "build/$r/examples/$e.exe"
            if (-not (Test-Path $f)) { throw "$f missing: build $r first" }
            $files += $f
          }
        }
      }
      $id = "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
      $dir = "gaeb-for-pascal-$id"
      $list = "$out/x86-$id.txt"
      $tar = "$out/x86-$id.tar"
      $ssh = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=8')
      $code = 0
      $exFailed = 0
      $log = @()
      $created = $false
      try {
        # test data as committed in HEAD (never the working tree: a local
        # file must not leave this machine), then the executables appended
        & git archive --format=tar -o $tar HEAD -- tests/data | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'git archive failed' }
        [IO.File]::WriteAllLines((Join-Path $Root $list), [string[]]$files)
        & tar.exe --no-recursion -rf $tar -T $list | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
        # set before mkdir: the folder may exist although the reply was lost
        $created = $true
        & ssh.exe @ssh $X86Host "mkdir D:\AI-Work\$dir" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "ssh to $X86Host failed (exit code $LASTEXITCODE; switched off?)" }
        & scp.exe -q @ssh $tar "${X86Host}:D:/AI-Work/$dir/x86.tar" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'scp failed' }
        & ssh.exe @ssh $X86Host "cd /d D:\AI-Work\$dir && tar -xf x86.tar && del x86.tar" | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'unpacking failed' }
        foreach ($r in $X86Runners) {
          $rlog = @(& ssh.exe @ssh $X86Host "cd /d D:\AI-Work\$dir && build\$r\$ProgramName.exe ." 2>&1 | ForEach-Object { "$_" })
          $rcode = $LASTEXITCODE
          if ($rcode -ne 0) { $code = $rcode }
          $log += "--- $r (exit code $rcode)"
          $log += $rlog
          Write-Host "  $r" -ForegroundColor Cyan
          $rlog | Where-Object { $_ -match 'test\(s\)|^FAIL|^ERROR' } | ForEach-Object { Write-Host "    $_" }
          # the tail without the summary line, which is already shown above
          if ($rcode -ne 0) { $rlog | Select-Object -Last 15 | Where-Object { $_ -notmatch 'test\(s\)' } | ForEach-Object { Write-Host "    $_" } }
          if (-not $withExamples -or $r -like '*-checked') { continue }
          # same order and arguments as Invoke-Examples; later examples read
          # what earlier ones wrote into the examples folder
          $rFailed = 0
          foreach ($ex in $Examples) {
            $argText = ($ex.Args | ForEach-Object { '"' + $_ + '"' }) -join ' '
            $elog = @(& ssh.exe @ssh $X86Host "cd /d D:\AI-Work\$dir\build\$r\examples && $($ex.Name).exe $argText" 2>&1 | ForEach-Object { "$_" })
            $ecode = $LASTEXITCODE
            $log += "--- $r example $($ex.Name) $argText (exit code $ecode)"
            $log += $elog
            if ($ecode -ne 0) {
              $elog | Select-Object -Last 15 | ForEach-Object { Write-Host "    $_" }
              Write-Host "    FAIL example $($ex.Name): exit code $ecode" -ForegroundColor Red
              $rFailed++
            }
          }
          Write-Host "    examples: $rFailed failure(s)"
          $exFailed += $rFailed
        }
      } finally {
        try {
          if ($created) {
            & ssh.exe @ssh $X86Host "if exist D:\AI-Work\$dir rmdir /s /q D:\AI-Work\$dir" | Out-Host
            if ($LASTEXITCODE -ne 0) {
              Write-Host "  could not remove D:\AI-Work\$dir on $X86Host" -ForegroundColor Red
              $code = 1
            }
          }
        } finally {
          foreach ($f in @($tar, $list)) {
            if (Test-Path $f) {
              try { Remove-Item -Force $f } catch { Write-Host "  could not remove $f" -ForegroundColor Red; $code = 1 }
            }
          }
        }
      }
      $log | Set-Content -Encoding utf8 "$out/build.log"
      return @{ Name = $Name; Build = 0; Diag = 0; Run = $code; Examples = $exFailed; Log = $log }
    }
    default { throw "Unknown toolchain: $Name" }
  }

  $log = @($log | ForEach-Object { "$_" })
  $log | Set-Content -Encoding utf8 "$out/build.log"
  $diag = Count-OwnDiagnostics $log
  $result = @{ Name = $Name; Build = $code; Diag = $diag.Count; Run = $null; Log = $log }
  if ($code -ne 0) {
    $log | Select-Object -Last 30 | ForEach-Object { Write-Host "  $_" }
    return $result
  }
  $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
  # with x86 in the list, d7 runs there only (see the help text); d7-checked
  # is not among the x86 runners, so it still runs here
  $onX86Only = $X86Present -and ($Name -eq 'd7')
  if (-not $NoRun) {
    if (-not $onX86Only) {
      if ($runCmd) { & $runCmd | Out-Host } else { & $exe $Root @RunArgs | Out-Host }
      $result.Run = $LASTEXITCODE
    } else {
      Write-Host '  tests run on x86'
    }
    if (-not $Checked -and $Program -eq 'tests/LandrixGaebTests.dpr') {
      $result.Examples = Invoke-Examples $Name $Base $result $onX86Only
    }
  }
  return $result
}

# x86 runs the runners built in this call, so it comes last
$X86Present = $expanded -contains 'x86'
if ($X86Present) { $expanded = @($expanded | Where-Object { $_ -ne 'x86' }) + @('x86') }
$results = @()
foreach ($t in $expanded) {
  Write-Host "=== $t ===" -ForegroundColor Cyan
  try {
    $results += Invoke-Toolchain $t
  } catch {
    Write-Host "  $_" -ForegroundColor Red
    $results += @{ Name = $t; Build = -1; Diag = 0; Run = $null }
  }
}

Write-Host ''
Write-Host 'Summary' -ForegroundColor Cyan
$failed = $false
foreach ($r in $results) {
  $state = 'OK'
  if ($r.Build -ne 0) { $state = 'BUILD FAILED'; $failed = $true }
  elseif ($r.Diag -gt 0 -and -not $AllowWarnings) { $state = "WARNINGS ($($r.Diag))"; $failed = $true }
  if ($r.Build -eq 0 -and $null -ne $r.Run -and $r.Run -ne 0) { $state = "TESTS FAILED"; $failed = $true }
  elseif ($r.Examples -gt 0) { $state = "EXAMPLES FAILED ($($r.Examples))"; $failed = $true }
  '{0,-30} {1}' -f $r.Name, $state | Write-Host
}
if ($failed) { exit 1 } else { exit 0 }

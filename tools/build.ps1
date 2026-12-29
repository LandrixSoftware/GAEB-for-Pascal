<#
.SYNOPSIS
  Builds and runs the GAEB-for-Pascal test runner with one or more toolchains.

.DESCRIPTION
  Every toolchain writes to build/<toolchain>/ so compiled units never mix.
  Compiler warnings, hints and notes that point into a source file (own code
  or the LandrixXml submodule) count as failures (target: zero on all
  compilers). Exit code 0 = everything green.

  Requires the submodule: git submodule update --init

  Toolchain names:
    fpc322-linux fpc324-linux fpc331-linux   FPC under WSL (x86_64-linux)
    fpc324-win32 fpc324-win64                FPC on Windows (fpc322-win32 and
                                             fpc322-win64 exist as well)
    d6 d7                                    Delphi 6 / Delphi 7 (Win32)
    d13-win32 d13-win64                      Delphi 13
    d13-osxarm64                             Delphi 13 macOS ARM64 (LLVM back end),
                                             compile only: every unit under source/,
                                             tests/ and external/landrix-xml/source
                                             is compiled, nothing is linked or run,
                                             because the macOS SDK is not imported
    mac                                      FPC 3.2.4 on the Mac via SSH
    fpc331-winarm                            FPC on Windows ARM64 via SSH
    fpc322-linuxarm fpc324-linuxarm
    fpc331-linuxarm                          FPC under WSL on the same ARM64
                                             machine (aarch64-linux) via SSH
  Append "-checked" to any toolchain but mac (e.g. fpc324-linux-checked,
  d6-checked) to build with overflow and range checking, as consuming
  projects may do in debug builds.
  Sets: work (while working, and before a commit that changes only
        documentation, comments, tests or test data: fpc324-win64, d6),
        min (fpc324-linux, fpc324-linux-checked, d6, d13-win32),
        dev (before a commit that changes the library sources:
        fpc324-win64, fpc324-win32, fpc324-linux-checked, d6, d13-win32,
        d13-win64),
        all (before a release: everything above plus fpc324-linux,
        fpc322-linux, fpc331-linux, d6-checked, d7, d13-win64-checked,
        d13-osxarm64, mac and the ARM64 toolchains, also
        fpc324-linuxarm-checked).
  FPC 3.2.4 is the FPC of every set; FPC 3.2.2 stays supported and is
  built and tested once per release (fpc322-linux and fpc322-linuxarm in
  the set all).

  ARM64 machine (SSH alias arm-tests, Windows 11 on ARM with WSL): the
  toolchains *-winarm and *-linuxarm are built and run there, tests and
  examples, each in a fresh folder under D:\AI-Work that is removed
  afterwards. It gets the sources (tracked and not ignored files of source/,
  tests/, examples/ and external/landrix-xml/source) and the test data of
  HEAD (git archive: no uncommitted test data), never tests/data/local* or
  Specification/. So the tests that need those skip there, and -Full has no
  effect. The build log comes back into build/<toolchain>/build.log; the
  executables go with the folder.

  The ARM64 machine and the Mac are not always on. One that does not answer
  at the start is no failure of the code: its toolchains are listed as NOT
  RUN. A connection lost later counts as a failure.

  Exit codes: 0 everything green, 1 a failure, 3 no failure, but toolchains
  that did not run.

  Examples: after the tests, every example of the list $Examples
  (examples/<Name>/<Name>.dpr) is compiled into build/<toolchain>/examples/
  (reusing the compiled units) and run there in a fixed order with fixed
  arguments; a build error, a diagnostic or an exit code other than 0 fails
  the toolchain. Not for mac, d13-osxarm64 and the -checked variants, not
  with -NoRun, and only for the default program.

  Build lock: a run holds build/<toolchain>/build.lock (PID, program, start
  time) while it compiles into that folder and runs its tests and examples
  there. A second run that needs the same folder (also with another
  -Program) waits for it, up to 15 minutes, and then fails. The file is
  removed when its holder ends, also when it is killed; a lock left behind
  by a crash is taken over with a warning.

  WSL (*-linux): compiling on /mnt/<drive> is slow (9P file system), so a
  snapshot of source/, tests/ (without tests/data), examples/ and
  external/landrix-xml/source (tracked and not ignored files) goes to
  ~/landrix-build/<checkout>/<toolchain>/ in WSL and is compiled there with
  -B into a cleared unit folder; the test runner and the examples are copied
  back to build/<toolchain>/. Tests and examples run from the repository as
  before, so they read tests/data and tests/data/local.

.EXAMPLE
  ./tools/build.ps1                 # minimum set
  ./tools/build.ps1 work            # while working
  ./tools/build.ps1 dev             # before a commit that changes the sources
  ./tools/build.ps1 all             # before a release
  ./tools/build.ps1 d6,d7 -NoRun
  ./tools/build.ps1 fpc331-winarm,fpc324-linuxarm
  ./tools/build.ps1 fpc324-linux -Full   # local tests over tests/data/local-full/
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
# messages of wsl.exe itself in UTF-8 instead of UTF-16
$env:WSL_UTF8 = '1'

$Delphi6  = 'D:\Projekte\Borland\Delphi6'
$Delphi7  = 'D:\Projekte\Borland\Delphi7'
$Delphi13 = 'C:\Program Files (x86)\Embarcadero\Studio\37.0'
$LocalBin = Join-Path $env:USERPROFILE '.local\bin'
# the tar of Windows: from Git Bash another tar.exe comes first in the PATH
$Tar = Join-Path $env:SystemRoot 'System32\tar.exe'
$ArmHost = 'arm-tests'
$MacHost = 'macos-tests'
$SshOptions = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=8')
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
  'work' = @('fpc324-win64', 'd6')
  'min' = @('fpc324-linux', 'fpc324-linux-checked', 'd6', 'd13-win32')
  'dev' = @('fpc324-win64', 'fpc324-win32', 'fpc324-linux-checked', 'd6', 'd13-win32', 'd13-win64')
  'all' = @('fpc324-linux', 'fpc324-linux-checked', 'fpc322-linux', 'fpc331-linux',
            'fpc324-win32', 'fpc324-win64',
            'd6', 'd6-checked', 'd7', 'd13-win32', 'd13-win64', 'd13-win64-checked',
            'd13-osxarm64', 'mac',
            'fpc331-winarm', 'fpc322-linuxarm', 'fpc324-linuxarm', 'fpc324-linuxarm-checked', 'fpc331-linuxarm')
}

$expanded = @()
foreach ($t in ($Toolchains -join ',').Split(',')) {
  # names are case-insensitive: d6 and D6 are one folder and need one lock
  $t = $t.Trim().ToLowerInvariant()
  if ($t -eq '') { continue }
  if ($Sets.ContainsKey($t)) { $expanded += $Sets[$t] } else { $expanded += $t }
}

$Program = ($Program -replace '\\', '/') -replace '^\./', ''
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

# The WSL build folder of this checkout: the folder name plus a hash of the
# full path, so the main checkout and its worktrees never share one.
$sha = [Security.Cryptography.SHA256]::Create()
$hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Root.ToLowerInvariant()))
$sha.Dispose()
$CheckoutId = ((Split-Path -Leaf $Root) -replace '[^A-Za-z0-9_.-]', '_') + '-' +
  (($hash[0..3] | ForEach-Object { $_.ToString('x2') }) -join '')

# Build locks: toolchain name -> open lock file of this process. The file is
# opened with delete-on-close and without delete sharing: nobody else can
# remove it while this process lives, and Windows removes it when the
# process ends, however it ends.
$LockWaitMinutes = 15
$script:Locks = @{}

# The content of a lock file ("PID 123, LandrixGaebTests, since ..."), or
# $null if it cannot be read (gone, or just being created).
function Get-LockHolder([string]$Path) {
  try {
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
    try {
      $text = (New-Object IO.StreamReader($fs)).ReadToEnd().Trim()
    } finally {
      $fs.Dispose()
    }
    if ($text -eq '') { return $null }
    return $text
  } catch {
    return $null
  }
}

# Takes the lock of build/<Name> if it is free; $true if this process holds
# it now. A lock file that can be removed has no live holder (a crash or a
# power loss left it): it is taken over with a warning.
function Enter-BuildLockOnce([string]$Name) {
  if ($script:Locks.ContainsKey($Name)) { return $true }
  $dir = Join-Path $Root "build/$Name"
  New-Item -ItemType Directory -Force $dir | Out-Null
  $path = Join-Path $dir 'build.lock'
  for ($attempt = 0; $attempt -lt 2; $attempt++) {
    try {
      $fs = New-Object IO.FileStream($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write,
        [IO.FileShare]::Read, 4096, [IO.FileOptions]::DeleteOnClose)
    } catch {
      $holder = Get-LockHolder $path
      try {
        [IO.File]::Delete($path)
      } catch {
        return $false  # held, or just being released
      }
      if (-not (Test-Path $path) -and $null -ne $holder) {
        $state = 'not running'
        if ($holder -match '^PID (\d+)' -and $null -ne (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue)) {
          $state = 'running, but it does not hold the file'
        }
        Write-Host "  build/${Name}: stale lock taken over ($holder; $state)" -ForegroundColor Yellow
      }
      continue
    }
    $text = 'PID {0}, {1}, since {2}' -f $PID, $ProgramName, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    $fs.Write($bytes, 0, $bytes.Length)
    $fs.Flush()
    $script:Locks[$Name] = $fs
    return $true
  }
  return $false
}

# Takes the locks of build/<Name> for all names together, waiting for other
# runs up to $LockWaitMinutes; throws when the time is up. All or none: while
# one folder is busy, the others taken meanwhile are given back, so two runs
# never hold part of each other's set and wait for the rest.
function Enter-BuildLock([string[]]$Names) {
  $Names = @($Names | Sort-Object -Unique)
  $deadline = (Get-Date).AddMinutes($LockWaitMinutes)
  $told = $false
  while ($true) {
    $taken = @()
    $busy = $null
    foreach ($n in $Names) {
      $had = $script:Locks.ContainsKey($n)
      if (-not (Enter-BuildLockOnce $n)) { $busy = $n; break }
      if (-not $had) { $taken += $n }
    }
    if ($null -eq $busy) {
      if ($told) { Write-Host "  build/$($Names -join ', build/') free, going on" -ForegroundColor Yellow }
      return
    }
    foreach ($n in $taken) { Exit-BuildLock $n }
    $holder = Get-LockHolder (Join-Path $Root "build/$busy/build.lock")
    if ((Get-Date) -gt $deadline) {
      throw "build/$busy still in use by another build after $LockWaitMinutes min ($holder)"
    }
    if (-not $told) {
      Write-Host "  build/$busy is in use by another build ($holder), waiting (up to $LockWaitMinutes min)" -ForegroundColor Yellow
      $told = $true
    }
    Start-Sleep -Seconds 2
  }
}

function Exit-BuildLock([string]$Name) {
  if (-not $script:Locks.ContainsKey($Name)) { return }
  $script:Locks[$Name].Dispose()  # removes the file (delete-on-close)
  $script:Locks.Remove($Name)
}

function Exit-AllBuildLocks {
  foreach ($n in @($script:Locks.Keys)) { Exit-BuildLock $n }
}

# The WSL build folder of a toolchain (a bash expression).
function Get-WslBuildDir([string]$Name) {
  return "`$HOME/landrix-build/$CheckoutId/$Name"
}

# Throws if a list of files for another machine contains the local corpus
# or the GAEB specification: they never leave this machine.
function Assert-NoLocalData([string[]]$Files) {
  if (@($Files | Where-Object { $_ -match '^(\./)?(tests/data/local|Specification)' }).Count -gt 0) {
    throw 'the snapshot contains tests/data/local* or Specification/: not sent'
  }
}

# The files of a source snapshot: source/, tests/ (without tests/data),
# examples/ and the LandrixXml sources (tracked and not ignored files that
# exist, as the Mac runner takes them).
function Get-SnapshotFiles {
  $files = @(git -c core.quotepath=off ls-files -co --exclude-standard source tests examples)
  if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
  $sub = @(git -c core.quotepath=off -C external/landrix-xml ls-files -co --exclude-standard source)
  if ($LASTEXITCODE -ne 0) { throw 'git ls-files in external/landrix-xml failed' }
  $files += @($sub | ForEach-Object { "external/landrix-xml/$_" })
  $files = @($files | Where-Object { $_ -notlike 'tests/data/*' -and (Test-Path -LiteralPath $_ -PathType Leaf) })
  return $files
}

# Copies the source snapshot into <wsl build dir>/src, after clearing src/,
# out/ and examples/ there. Returns the list of files.
function New-WslSnapshot([string]$Name) {
  $out = "build/$Name"
  $files = @(Get-SnapshotFiles)
  $list = "$out/snapshot.txt"
  $tarFile = "$out/snapshot.tar"
  try {
    [IO.File]::WriteAllLines((Join-Path $Root $list), [string[]]$files)
    & $Tar --no-recursion -cf $tarFile -T $list | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
    $n = Get-WslBuildDir $Name
    $cmd = "n=$n; rm -rf `$n/src `$n/out `$n/examples && mkdir -p `$n/src `$n/out `$n/examples && tar -xf '$WslRoot/$tarFile' -C `$n/src"
    & wsl.exe -e bash -lc $cmd | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'copying the sources into the WSL file system failed' }
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $tarFile, $list
  }
  return $files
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
  @{ Name = 'LegacyToXml'; Args = @("$LegacyData/request.p83", 'request-p83.x83') },
  @{ Name = 'LegacyToXml'; Args = @("$LegacyData/takeoff.d11", 'takeoff-d11.x31') },
  @{ Name = 'CheckGaeb';   Args = @('takeoff-d11.x31') }
)

# Compiles and runs the examples with one toolchain of this machine; returns
# the number of failures and adds the compiler diagnostics to $Result.Diag.
function Invoke-Examples([string]$Name, [string]$Base, $Result) {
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
        # compiled in the WSL snapshot of the test runner build, reusing its
        # units; the executable comes back to build/<toolchain>/examples/
        $fpc = "~/.local/bin/fpc$($Matches[1])"
        $n = Get-WslBuildDir $Name
        $cmd = "n=$n; cd `$n/src || exit 90; $fpc -vewnhi $($FpcPaths -join ' ') -FU../out -FE../examples '$dpr' 2>&1; c=`$?; " +
          "if [ `$c -eq 0 ]; then cp `$n/examples/$($ex.Name) '$WslRoot/$exOut/$($ex.Name)' || c=91; fi; exit `$c"
        $log = & wsl.exe -e bash -lc $cmd
        $code = $LASTEXITCODE
        if ($code -eq 90) { $log = @($log) + 'the WSL snapshot is missing' }
        if ($code -eq 91) { $log = @($log) + "copying $($ex.Name) back to $exOut failed" }
        $argText = ($ex.Args | ForEach-Object { "'$_'" }) -join ' '
        $runCmd = { & wsl.exe -e bash -lc "cd '$WslRoot/$exOut' && './$($ex.Name)' $argText" }
      }
      '^fpc\d+-win(32|64)$' {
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
  Write-Host "  examples: $failed failure(s)"
  return $failed
}

# The machine a toolchain runs on, $null for this one.
function Get-RemoteHost([string]$Name) {
  if ($Name -eq 'mac') { return $MacHost }
  if ($Name -match '^fpc\d+-(win|linux)arm(-checked)?$') { return $ArmHost }
  return $null
}

# ssh writes to stderr when the machine does not answer; with 'Stop' that
# would end the script.
function Test-RemoteHost([string]$HostName) {
  $saved = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & ssh.exe -n -o BatchMode=yes -o ConnectTimeout=8 $HostName 'exit' 2>$null | Out-Null
    return $LASTEXITCODE -eq 0
  } catch {
    return $false
  } finally {
    $ErrorActionPreference = $saved
  }
}

# A command on the ARM64 machine (cmd shell): its output lines and exit
# code. Without ssh's own "**" notes on stderr.
function Invoke-Arm([string]$Command) {
  $saved = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $lines = @(& ssh.exe -n @SshOptions $ArmHost $Command 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^\*\* ' })
    return @{ Lines = $lines; Code = $LASTEXITCODE }
  } finally {
    $ErrorActionPreference = $saved
  }
}

# Builds and runs one toolchain on the ARM64 machine, tests and (with
# -WithExamples) examples, in a fresh folder under D:\AI-Work that is
# removed afterwards. $Fpc: the wrapper there (fpc331-winarm.cmd in Windows,
# fpc324 in WSL); $Kind: win or linux.
function Invoke-ArmToolchain([string]$Name, [string]$Fpc, [string]$Kind, [string[]]$Options, [bool]$WithExamples) {
  $out = "build/$Name"
  $files = @(Get-SnapshotFiles)
  if ($files -notcontains $Program) { throw "${Name}: $Program is not among the files copied to $ArmHost" }
  if ($Program -match '[^A-Za-z0-9_./-]') { throw "${Name}: the program name '$Program' needs quoting on the remote side" }
  $id = "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
  $dir = "D:\AI-Work\gaeb-for-pascal-$id"
  $list = "$out/snapshot.txt"
  $tarFile = "$out/snapshot.tar"
  # the compiler call and the start of a program, both from a folder there
  if ($Kind -eq 'win') {
    $compile = { param($Line) "%USERPROFILE%\.local\bin\$Fpc.cmd $Line 2>&1" }
    $start = { param($Exe, $Arguments) (($Exe -replace '/', '\') + '.exe ' + (($Arguments | ForEach-Object { "`"$_`"" }) -join ' ')) }
  } else {
    # bash -l for the PATH of the user there
    $compile = { param($Line) "wsl.exe -e bash -lc `"~/.local/bin/$Fpc $Line 2>&1`"" }
    $start = { param($Exe, $Arguments) ("wsl.exe -e bash -lc `"./$Exe " + (($Arguments | ForEach-Object { "'$_'" }) -join ' ') + '"') }
  }
  $created = $false
  $result = @{ Name = $Name; Build = -1; Diag = 0; Run = $null; Log = @() }
  try {
    # test data as committed in HEAD (never the working tree: a local file
    # must not leave this machine), then the sources appended
    & git archive --format=tar -o $tarFile HEAD -- tests/data | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'git archive failed' }
    [IO.File]::WriteAllLines((Join-Path $Root $list), [string[]]$files)
    & $Tar --no-recursion -rf $tarFile -T $list | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
    $names = @(& $Tar -tf $tarFile)
    if ($LASTEXITCODE -ne 0) { throw 'reading the snapshot failed' }
    Assert-NoLocalData $names
    # set before mkdir: the folder may exist although the reply was lost
    $created = $true
    $r = Invoke-Arm "mkdir $dir\$($out -replace '/', '\')\examples"
    if ($r.Code -ne 0) { throw "creating $dir on $ArmHost failed (exit code $($r.Code)): $($r.Lines -join ' ')" }
    & scp.exe -q @SshOptions $tarFile "${ArmHost}:$($dir -replace '\\', '/')/snapshot.tar" | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'scp failed' }
    $r = Invoke-Arm "cd /d $dir && tar -xf snapshot.tar && del snapshot.tar"
    if ($r.Code -ne 0) { throw "unpacking failed: $($r.Lines -join ' ')" }
    $r = Invoke-Arm "cd /d $dir && $(& $compile "-B -vewnhi $($Options -join ' ') $($FpcPaths -join ' ') -FU$out -FE$out $Program")"
    $result.Log = $r.Lines
    $result.Build = $r.Code
    $r.Lines | Set-Content -Encoding utf8 "$out/build.log"
    $diag = Count-OwnDiagnostics $r.Lines
    $result.Diag = $diag.Count
    if ($r.Code -ne 0) {
      $r.Lines | Select-Object -Last 30 | ForEach-Object { Write-Host "  $_" }
      return $result
    }
    $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    if ($NoRun) { return $result }
    $r = Invoke-Arm "cd /d $dir && $(& $start "$out/$ProgramName" @('.'))"
    $r.Lines | ForEach-Object { Write-Host $_ }
    $result.Run = $r.Code
    if (-not $WithExamples) { return $result }

    # the examples: same order and arguments as Invoke-Examples, later ones
    # read what earlier ones wrote
    $exOut = "$out/examples"
    New-Item -ItemType Directory -Force $exOut | Out-Null
    $failed = 0
    $compiled = @{}
    foreach ($ex in $Examples) {
      if (-not $compiled.ContainsKey($ex.Name)) {
        $r = Invoke-Arm "cd /d $dir && $(& $compile "-vewnhi $($FpcPaths -join ' ') -FU$out -FE$exOut examples/$($ex.Name)/$($ex.Name).dpr")"
        $r.Lines | Set-Content -Encoding utf8 "$exOut/$($ex.Name).build.log"
        $diag = Count-OwnDiagnostics $r.Lines
        $result.Diag += $diag.Count
        $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        $compiled[$ex.Name] = $r.Code -eq 0
        if ($r.Code -ne 0) {
          $r.Lines | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
          Write-Host "FAIL example $($ex.Name): build" -ForegroundColor Red
        }
      }
      if (-not $compiled[$ex.Name]) { $failed++; continue }
      $r = Invoke-Arm "cd /d $dir\$($exOut -replace '/', '\') && $(& $start $ex.Name $ex.Args)"
      $r.Lines | Set-Content -Encoding utf8 "$exOut/$($ex.Name).run.log"
      if ($r.Code -ne 0) {
        $r.Lines | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
        Write-Host "FAIL example $($ex.Name): exit code $($r.Code)" -ForegroundColor Red
        $failed++
      }
    }
    Write-Host "  examples: $failed failure(s)"
    $result.Examples = $failed
    return $result
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $tarFile, $list
    if ($created) {
      $r = Invoke-Arm "rmdir /s /q $dir & if exist $dir exit 1"
      if ($r.Code -ne 0) {
        Write-Host "  could not remove $dir on ${ArmHost}: remove it by hand" -ForegroundColor Red
        $result.Build = -1
      }
    }
  }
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
      $opts = "-B -vewnhi $($fpcChecks -join ' ') $($FpcPaths -join ' ')"
      $files = New-WslSnapshot $Name
      if ($files -contains $Program) {
        # compiled in the WSL file system (see the help text); the
        # executable comes back to build/<toolchain>/
        $n = Get-WslBuildDir $Name
        $cmd = "n=$n; cd `$n/src || exit 90; $fpc $opts -FU../out -FE../out '$Program' 2>&1; c=`$?; " +
          "if [ `$c -eq 0 ]; then rm -f '$WslRoot/$out/$ProgramName' && cp `$n/out/$ProgramName '$WslRoot/$out/$ProgramName' || c=91; fi; exit `$c"
        $log = & wsl.exe -e bash -lc $cmd
        $code = $LASTEXITCODE
        if ($code -eq 90) { $log = @($log) + 'the WSL snapshot is missing' }
        if ($code -eq 91) { $log = @($log) + "copying $ProgramName back to $out failed" }
      } else {
        # a program outside the snapshot: compiled in place
        $cmd = "cd '$WslRoot' && $fpc $opts -FU$out -FE$out '$Program' 2>&1"
        $log = & wsl.exe -e bash -lc $cmd
        $code = $LASTEXITCODE
      }
      $runCmd = { & wsl.exe -e bash -lc "cd '$WslRoot' && './build/$Name/$ProgramName' '$WslRoot' $($RunArgs -join ' ')" }
    }
    '^(fpc\d+)-(win|linux)arm$' {
      # the wrappers there: fpc331-winarm.cmd in Windows, fpc324 in WSL
      $kind = $Matches[2]
      $fpc = if ($kind -eq 'win') { $Base } else { $Matches[1] }
      return Invoke-ArmToolchain $Name $fpc $kind $fpcChecks (-not $Checked -and $Program -eq 'tests/LandrixGaebTests.dpr')
    }
    '^fpc\d+-win(32|64)$' {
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
      # the runner copies the tracked and not ignored files of the repository
      $files = @(git -c core.quotepath=off ls-files -co --exclude-standard)
      if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
      Assert-NoLocalData $files
      $log = & $MacRunner -Repository $Root -Program $Program -UnitPath $UnitDirs -HostAlias $MacHost -NoRun:$NoRun 2>&1
      $code = $LASTEXITCODE
      $log = @($log | ForEach-Object { "$_" })
      $log | Set-Content -Encoding utf8 "$out/build.log"
      Count-OwnDiagnostics $log | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
      $log | Where-Object { $_ -match 'test\(s\)|^FAIL|^ERROR|Fatal|Error:' } | ForEach-Object { Write-Host $_ }
      return @{ Name = $Name; Build = $code; Diag = (Count-OwnDiagnostics $log).Count; Run = $code; Log = $log }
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
  if (-not $NoRun) {
    if ($runCmd) { & $runCmd | Out-Host } else { & $exe $Root @RunArgs | Out-Host }
    $result.Run = $LASTEXITCODE
    if (-not $Checked -and $Program -eq 'tests/LandrixGaebTests.dpr') {
      $result.Examples = Invoke-Examples $Name $Base $result
    }
  }
  return $result
}

$expanded = @($expanded | Select-Object -Unique)
$results = @()
# toolchains on a machine that does not answer do not run
$notRun = @{}
foreach ($h in @($expanded | ForEach-Object { Get-RemoteHost $_ } | Where-Object { $_ } | Select-Object -Unique)) {
  if (Test-RemoteHost $h) { continue }
  Write-Host "  $h does not answer: its toolchains do not run" -ForegroundColor Yellow
  foreach ($t in $expanded) {
    if ((Get-RemoteHost $t) -eq $h) { $notRun[$t] = @{ Name = $t; Build = 0; Diag = 0; Run = $null; State = "NOT RUN ($h does not answer)" } }
  }
}
# The locks this process holds end with the run, also when it fails or is
# stopped with Ctrl+C in a shell that goes on (the files would stay open).
try {
  foreach ($t in $expanded) {
    if ($notRun.ContainsKey($t)) { $results += $notRun[$t]; continue }
    Write-Host "=== $t ===" -ForegroundColor Cyan
    try {
      Enter-BuildLock @($t)
      $results += Invoke-Toolchain $t
    } catch {
      Write-Host "  $_" -ForegroundColor Red
      $results += @{ Name = $t; Build = -1; Diag = 0; Run = $null }
    } finally {
      Exit-BuildLock $t
    }
  }
} finally {
  Exit-AllBuildLocks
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
  if ($r.State) { $state = $r.State }
  '{0,-30} {1}' -f $r.Name, $state | Write-Host
}
if ($failed) { exit 1 } elseif ($notRun.Count -gt 0) { exit 3 } else { exit 0 }

# Run from the directory populated by tests/defogger/test_issue309.sh.
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path .\defogger.exe).Path

function Invoke-RawLine {
    param([string]$Path, [string]$ArgumentLine)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Path
    $psi.Arguments = $ArgumentLine
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    if (-not $p.Start()) { throw 'Cannot start observer' }
    $ms = New-Object System.IO.MemoryStream
    $outTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(20000)) {
        try { $p.Kill() } catch { }
        throw "Observer did not exit within 20 seconds: $Path $ArgumentLine"
    }
    if (-not $outTask.Wait(5000)) { throw 'Observer stdout drain timed out' }
    if (-not $errTask.Wait(5000)) { throw 'Observer stderr drain timed out' }
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $ms.ToArray(); Err = $errTask.Result }
}

function Invoke-RawExe {
    param([string]$Path, [string[]]$Arguments)
    $quoted = @()
    foreach ($a in $Arguments) {
        if ($a -match '[\s"]') {
            $quoted += '"' + ($a -replace '"', '\"') + '"'
        } else {
            $quoted += $a
        }
    }
    return Invoke-RawLine $Path ($quoted -join ' ')
}

function Invoke-Raw {
    param([string[]]$Arguments)
    return Invoke-RawExe $exe $Arguments
}

function Assert-Bytes {
    param([string]$Name, [byte[]]$Expected, [byte[]]$Actual)
    if ([Convert]::ToBase64String($Expected) -ne [Convert]::ToBase64String($Actual)) {
        throw "Mismatched bytes: $Name ($($Expected.Length) vs $($Actual.Length))"
    }
}

function Assert-Success {
    param([string]$Name, [string[]]$Arguments)
    $r = Invoke-Raw $Arguments
    if ($r.Code -ne 0) { throw "$Name failed with $($r.Code): $($r.Err)" }
    if ($r.Err.Length -ne 0) { throw "$Name wrote stderr: $($r.Err)" }
    return $r
}

function Assert-Failure {
    param([string]$Name, [string[]]$Arguments, [int]$Code)
    $r = Invoke-Raw $Arguments
    if ($r.Code -ne $Code) { throw "$Name returned $($r.Code), expected ${Code}: $($r.Err)" }
    if ($r.Out.Length -ne 0) { throw "$Name unexpectedly wrote stdout" }
    return $r
}

function Assert-FailureLine {
    param([string]$Name, [string]$ArgumentLine, [int]$Code)
    $r = Invoke-RawLine $exe $ArgumentLine
    if ($r.Code -ne $Code) { throw "$Name returned $($r.Code), expected ${Code}: $($r.Err)" }
    if ($r.Out.Length -ne 0) { throw "$Name unexpectedly wrote stdout" }
    return $r
}

function Start-Child([string]$program = '.\child32.exe') {
    $child = New-Object System.Diagnostics.Process
    $child.StartInfo.FileName = (Resolve-Path $program).Path
    $child.StartInfo.UseShellExecute = $false
    $child.StartInfo.RedirectStandardInput = $true
    $child.StartInfo.RedirectStandardOutput = $true
    $child.StartInfo.CreateNoWindow = $true
    if (-not $child.Start()) { throw 'Cannot launch WOW64 fixture' }
    $address = $child.StandardOutput.ReadLine()
    if ($address -notmatch '^0x[0-9a-f]{8}$') {
        $child.Kill()
        throw "Bad target address: $address"
    }
    return $child
}

function Stop-Child {
    param($Child)
    if ($null -eq $Child) { return }
    try {
        if (-not $Child.HasExited) {
            $Child.StandardInput.WriteLine('x')
            if (-not $Child.WaitForExit(5000)) { $Child.Kill() }
        }
    } catch { }
    $Child.Dispose()
}

function Wait-File {
    param([string]$Path, [int]$TimeoutMs = 5000)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        if (Test-Path -LiteralPath $Path) { return $true }
        Start-Sleep -Milliseconds 20
    }
    return $false
}

function Start-Observer {
    param([string]$Arguments)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    if (-not $p.Start()) { throw 'Cannot start interval observer' }
    return $p
}

# Cross-host byte identity with the portable memory.hydro diff engine.
$r = Assert-Success 'bounded diff' @('memory', 'diff', 'before.maps', 'after.maps', '--address-space', '3g')
Assert-Bytes 'bounded diff' ([IO.File]::ReadAllBytes((Join-Path $pwd 'expected-bounded.out'))) $r.Out
$r = Assert-Success 'unbounded diff' @('memory', 'diff', 'before.maps', 'after.maps')
Assert-Bytes 'unbounded diff' ([IO.File]::ReadAllBytes((Join-Path $pwd 'expected-unbounded.out'))) $r.Out
$r = Assert-Success 'CRLF diff' @('memory', 'diff', 'crlf-before.maps', 'crlf-after.maps', '--address-space', '4g')
Assert-Bytes 'CRLF diff' ([IO.File]::ReadAllBytes((Join-Path $pwd 'expected-crlf.out'))) $r.Out
$r = Assert-Success 'quoted paths' @('memory', 'diff', 'before space.maps', 'after space.maps', '--address-space', '3g')
Assert-Bytes 'quoted paths' ([IO.File]::ReadAllBytes((Join-Path $pwd 'expected-bounded.out'))) $r.Out

$top = Assert-Success 'top diff' @('memory','diff','before.maps','after.maps','--top','1')
Assert-Bytes 'top diff' $top.Out ([IO.File]::ReadAllBytes((Join-Path $pwd 'expected-top.out')))
$topText = [Text.Encoding]::ASCII.GetString($top.Out)
if ($topText -notmatch '(?m)^committed_net=81920 reserved_net=8192 ' -or
    $topText -notmatch '(?m)^net=90112$' -or $topText -notmatch 'new_addr=0x80000000' -or
    $topText -notmatch 'kind=heap before=4096 after=16384 change=12288 ') { throw 'incomplete --top report' }
$child = Start-Child '.\child2g.exe'
try {
    [void](Assert-Success '2 GiB snapshot' @('memory','snapshot',"$($child.Id)",'small.maps'))
    $small = [IO.File]::ReadAllText((Join-Path $pwd 'small.maps'))
    if (!$small.StartsWith("# address-space 2g`n")) { throw 'missing 2 GiB policy' }
    $self = Assert-Success '2 GiB self diff' @('memory','diff','small.maps','small.maps')
    if ([Text.Encoding]::ASCII.GetString($self.Out) -notmatch '(?m)largest_free_above_2g=0$') { throw 'incorrect 2 GiB free space' }
} finally { Stop-Child $child }

# Single snapshot, interval templates, default suffixes, finite counts, and
# bounded stop when the observed WOW64 target exits.
$child = $null
try {
    $child = Start-Child
    $id = $child.Id
    $maps = Assert-Success 'attach maps' @('attach', "$id", 'maps')
    $snap = Assert-Success 'snapshot' @('memory', 'snapshot', "$id", 'snap1.maps')
    if ($snap.Out.Length -ne 0) { throw 'snapshot wrote stdout' }
    $snapBytes = [IO.File]::ReadAllBytes((Join-Path $pwd 'snap1.maps'))
    $snapText = [Text.Encoding]::ASCII.GetString($snapBytes)
    $header = "# address-space 4g`n"
    if (!$snapText.StartsWith($header)) { throw 'missing large-address-aware policy' }
    Assert-Bytes 'snapshot vs attach maps' $maps.Out ([Text.Encoding]::ASCII.GetBytes($snapText.Substring($header.Length)))
    foreach ($tag in '[image]', '[free]', '[private]', '[reserved]', '[mapped]') {
        if ($snapText.IndexOf($tag) -lt 0) { throw "snapshot missing $tag" }
    }
    $self = Assert-Success 'self diff' @('memory', 'diff', 'snap1.maps', 'snap1.maps', '--address-space', '4g')
    $auto = Assert-Success 'auto-bound diff' @('memory', 'diff', 'snap1.maps', 'snap1.maps')
    Assert-Bytes 'auto 4 GiB' $self.Out $auto.Out
    $expanded = Assert-Success 'unchanged rows' @('memory','diff','snap1.maps','snap1.maps','--show-unchanged','--top','1')
    if ([Text.Encoding]::ASCII.GetString($expanded.Out) -notmatch '(?m)^0 old=') { throw 'missing unchanged row' }
    $selfText = [Text.Encoding]::ASCII.GetString($self.Out)
    if ($selfText -notmatch '(?m)^bounded_net=0$') { throw 'snapshot self diff did not conserve free space' }
    if ($child.HasExited) { throw 'snapshot terminated the target' }

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $interval = Assert-Success 'interval template' @('memory', 'snapshot', "$id", 'int-{n}.maps', '--interval', '150ms', '--count', '3')
    $sw.Stop()
    if ($interval.Out.Length -ne 0) { throw 'interval wrote stdout' }
    foreach ($i in 0..2) {
        if (-not (Test-Path -LiteralPath (Join-Path $pwd "int-$i.maps"))) { throw "missing int-$i.maps" }
    }
    if (Test-Path -LiteralPath (Join-Path $pwd 'int-3.maps')) { throw 'interval exceeded finite count' }
    if ($sw.ElapsedMilliseconds -lt 250 -or $sw.ElapsedMilliseconds -gt 10000) {
        throw "interval elapsed out of bounds: $($sw.ElapsedMilliseconds) ms"
    }
    $alias = Assert-Success 'interval alias percent' @('memory', 'interval', "$id", 'pct-%d.maps', '--interval', '100ms', '--count', '1')
    if ($alias.Out.Length -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $pwd 'pct-0.maps'))) {
        throw 'percent template or interval alias failed'
    }
    $plain = Assert-Success 'interval default suffix' @('memory', 'snapshot', "$id", 'plain.maps', '--interval', '0.12', '--count', '2')
    if (-not (Test-Path -LiteralPath (Join-Path $pwd 'plain.maps')) -or
        -not (Test-Path -LiteralPath (Join-Path $pwd 'plain.maps.1'))) {
        throw 'default interval filenames missing'
    }
    if (Test-Path -LiteralPath (Join-Path $pwd 'plain.maps.2')) { throw 'default interval exceeded count' }
    if ($child.HasExited) { throw 'interval snapshots terminated the target' }

    [IO.File]::WriteAllText((Join-Path $pwd 'replace-existing.maps'), 'old-content')
    $replace = Assert-Success 'replace existing' @('memory', 'snapshot', "$id", 'replace-existing.maps')
    if ($replace.Out.Length -ne 0) { throw 'replace-existing snapshot wrote stdout' }
    $replaceText = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $pwd 'replace-existing.maps')))
    if ($replaceText -eq 'old-content' -or $replaceText.IndexOf('[image]') -lt 0) {
        throw 'atomic replacement did not publish the complete snapshot'
    }

    # Failed publication must leave the previous destination and directory intact.
    [IO.File]::WriteAllText((Join-Path $pwd 'preserve.maps'), 'old-snapshot-content')
    $beforeNames = @(Get-ChildItem -Name | Sort-Object)
    $reader = [IO.File]::Open((Join-Path $pwd 'preserve.maps'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $blocked = Assert-Failure 'atomic preserve' @('memory', 'snapshot', "$id", 'preserve.maps') 1
    } finally {
        $reader.Dispose()
    }
    $afterNames = @(Get-ChildItem -Name | Sort-Object)
    if (($beforeNames -join "`n") -ne ($afterNames -join "`n")) {
        throw 'failed snapshot publication leaked or removed a file'
    }
    if ([IO.File]::ReadAllText((Join-Path $pwd 'preserve.maps')) -ne 'old-snapshot-content') {
        throw 'failed snapshot publication truncated the previous file'
    }

    # Long intervals still poll target liveness in bounded slices.
    $hugeChild = Start-Child
    try {
        $hid = $hugeChild.Id
        $huge = Start-Observer "memory snapshot $hid huge-{n}.maps --interval 1h --count 2"
        try {
            if (-not (Wait-File 'huge-0.maps')) { throw 'huge interval did not write first snapshot' }
            Start-Sleep -Milliseconds 150
            Stop-Child $hugeChild
            $hugeChild = $null
            $watch = [Diagnostics.Stopwatch]::StartNew()
            if (-not $huge.WaitForExit(3000)) {
                $huge.Kill()
                throw 'huge interval waited through the interval after target exit'
            }
            $watch.Stop()
            if ($huge.ExitCode -eq 0) { throw 'huge interval accepted target exit' }
            if ($watch.ElapsedMilliseconds -gt 2000) {
                throw "huge interval liveness check was not bounded: $($watch.ElapsedMilliseconds) ms"
            }
            if (Test-Path -LiteralPath (Join-Path $pwd 'huge-1.maps')) {
                throw 'huge interval wrote a second snapshot after target exit'
            }
        } finally {
            if (-not $huge.HasExited) { $huge.Kill() }
            $huge.Dispose()
        }
    } finally {
        Stop-Child $hugeChild
    }

    # Ctrl-Break cancellation stops a 1-hour interval cleanly with exit code 0.
    $cancelChild = Start-Child
    try {
        $cid = $cancelChild.Id
        $ctrlExe = (Resolve-Path .\ctrl.exe).Path
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $cancel = Invoke-RawExe $ctrlExe @('cancel-0.maps', $exe, "$cid", 'cancel-{n}.maps')
        $watch.Stop()
        if ($cancel.Code -ne 0) { throw "cancellation helper failed: $($cancel.Code) $($cancel.Err)" }
        if ($watch.ElapsedMilliseconds -gt 5000) {
            throw "cancellation was not bounded: $($watch.ElapsedMilliseconds) ms"
        }
        if (-not (Test-Path -LiteralPath (Join-Path $pwd 'cancel-0.maps'))) {
            throw 'cancellation test did not observe the first snapshot'
        }
        if (Test-Path -LiteralPath (Join-Path $pwd 'cancel-1.maps')) {
            throw 'cancellation test wrote a second snapshot'
        }
        if ($cancelChild.HasExited) { throw 'cancellation terminated the target' }
    } finally {
        Stop-Child $cancelChild
    }

    # A huge finite count is accepted without an artificial cap; cancellation
    # is bounded because target loss ends the observer promptly.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = "memory snapshot $id live-{n}.maps --interval 20ms --count 18446744073709551615"
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $live = New-Object System.Diagnostics.Process
    $live.StartInfo = $psi
    if (-not $live.Start()) { throw 'Cannot start interval observer' }
    try {
        if (-not (Wait-File 'live-0.maps') -or -not (Wait-File 'live-1.maps')) {
            throw 'interval observer did not produce initial snapshots'
        }
    } finally {
        Stop-Child $child
        $child = $null
    }
    if (-not $live.WaitForExit(5000)) {
        $live.Kill()
        throw 'interval observer did not stop after target exit'
    }
    if ($live.ExitCode -eq 0) { throw 'interval observer accepted target exit' }
    $live.Dispose()
    "PASS: cross-host diff identity, snapshot, interval templates/counts and target-exit cancellation"
} finally {
    Stop-Child $child
}

# Error behavior.
$child = $null
try {
    $child = Start-Child
    $id = $child.Id
    Assert-Failure 'diff missing args' @('memory', 'diff') 2 | Out-Null
    Assert-Failure 'diff one file' @('memory', 'diff', 'before.maps') 2 | Out-Null
    Assert-Failure 'diff bad bound' @('memory', 'diff', 'before.maps', 'after.maps', '--address-space', '5g') 2 | Out-Null
    Assert-Failure 'diff missing bound' @('memory', 'diff', 'before.maps', 'after.maps', '--address-space') 2 | Out-Null
    Assert-Failure 'diff unknown option' @('memory', 'diff', 'before.maps', 'after.maps', '--bogus') 2 | Out-Null
    Assert-FailureLine 'diff unterminated quote after option' 'memory diff before.maps after.maps --address-space 3g "unterminated' 2 | Out-Null
    Assert-FailureLine 'diff unterminated path quote' 'memory diff "before.maps after.maps' 2 | Out-Null
    Assert-FailureLine 'diff trailing quote' 'memory diff before.maps after.maps "unterminated' 2 | Out-Null
    Assert-FailureLine 'snapshot unterminated after options' "memory snapshot $id q.maps --interval 100ms --count 1 `"unterminated" 2 | Out-Null
    $small = Assert-Failure 'diff too small' @('memory', 'diff', 'before.maps', 'after.maps', '--address-space', '2g') 2
    if ($small.Err -notmatch 'smallest fitting bound: 3g') { throw 'missing 3g suggestion' }
    Assert-Failure 'diff missing file' @('memory', 'diff', 'before.maps', 'missing.maps') 1 | Out-Null
    Assert-Failure 'diff malformed' @('memory', 'diff', 'malformed.maps', 'after.maps') 1 | Out-Null
    Assert-Failure 'diff overlap' @('memory', 'diff', 'overlap.maps', 'after.maps') 1 | Out-Null
    Assert-Failure 'snapshot missing args' @('memory', 'snapshot') 2 | Out-Null
    Assert-Failure 'snapshot bad pid' @('memory', 'snapshot', 'notpid', 'x.maps') 2 | Out-Null
    Assert-Failure 'snapshot extra arg' @('memory', 'snapshot', "$id", 'x.maps', 'extra') 2 | Out-Null
    Assert-Failure 'snapshot nonexistent' @('memory', 'snapshot', '4294967295', 'x.maps') 1 | Out-Null
    if ([Environment]::Is64BitProcess) {
        Assert-Failure 'snapshot non-WOW64' @('memory', 'snapshot', "$PID", 'x.maps') 1 | Out-Null
    }
    Assert-Failure 'snapshot unwritable' @('memory', 'snapshot', "$id", 'no-such-dir\x.maps') 1 | Out-Null
    Assert-Failure 'interval missing interval' @('memory', 'interval', "$id", 'x-{n}.maps', '--count', '1') 2 | Out-Null
    Assert-Failure 'interval zero' @('memory', 'snapshot', "$id", 'z-{n}.maps', '--interval', '0', '--count', '1') 2 | Out-Null
    Assert-Failure 'interval count zero' @('memory', 'snapshot', "$id", 'z-{n}.maps', '--interval', '1', '--count', '0') 2 | Out-Null
    Assert-Failure 'interval bad duration' @('memory', 'snapshot', "$id", 'z-{n}.maps', '--interval', 'soon', '--count', '1') 2 | Out-Null
    Assert-Failure 'count without interval' @('memory', 'snapshot', "$id", 'z.maps', '--count', '2') 2 | Out-Null
    Assert-Failure 'unknown memory verb' @('memory', 'bogus') 2 | Out-Null
    "PASS: error exits and usage validation"
} finally {
    Stop-Child $child
}

"PASS: native Windows memory diff, snapshot, interval and error regressions"

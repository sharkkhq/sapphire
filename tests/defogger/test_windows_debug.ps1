# Native PS test for the opt-in WOW64 debugger. Run beside debug32.exe and defogger.exe.
$ErrorActionPreference = 'Stop'
$DebugExe = (Resolve-Path .\defogger.exe).Path
$ChildExe = (Resolve-Path .\debug32.exe).Path
# PE SizeOfImage bounds the frames that must resolve to the fixture under ASLR.
$pe = [IO.File]::ReadAllBytes($ChildExe)
$optionalHeader = [BitConverter]::ToInt32($pe, 0x3c) + 24
$imageSize = [BitConverter]::ToUInt32($pe, $optionalHeader + 56)

function Get-StderrText($p) {
    try {
        if ($p.HasExited) { return $p.StandardError.ReadToEnd() }
        $task = $p.StandardError.ReadToEndAsync()
        if ($task.Wait(250)) { return $task.Result }
    } catch { }
    return ''
}

function Start-Owned([string]$file, [string]$arguments, [string]$what) {
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo.FileName = $file
    $p.StartInfo.WorkingDirectory = (Get-Location).Path
    $p.StartInfo.Arguments = $arguments
    $p.StartInfo.UseShellExecute = $false
    $p.StartInfo.RedirectStandardInput = $true
    $p.StartInfo.RedirectStandardOutput = $true
    $p.StartInfo.RedirectStandardError = $true
    $p.StartInfo.CreateNoWindow = $true
    if (-not $p.Start()) { throw "Cannot launch $what" }
    return $p
}

function Start-Fixture {
    $p = Start-Owned $ChildExe '' 'owned WOW64 fixture'
    try {
        $line = Read-Line $p 5000 'fixture identity'
        if (-not ($line -match '^break=(0x[0-9a-f]{8}) hw1=(0x[0-9a-f]{8}) hw2=(0x[0-9a-f]{8}) watch=(0x[0-9a-f]{8}) main=(0x[0-9a-f]{8}) worker=(0x[0-9a-f]{8})$')) {
            throw "Bad fixture identity: $line"
        }
        $identity = $Matches
        Send-Line $p 'sites'
        $line = Read-Line $p 5000 'fixture call sites'
        if (-not ($line -match '^image=(0x[0-9a-f]{8}) sw=(0x[0-9a-f]{8}) hw1=(0x[0-9a-f]{8}) hw2=(0x[0-9a-f]{8}) guess=(0x[0-9a-f]{8})$')) {
            throw "Bad fixture call sites: $line"
        }
        $returns = @{}
        $returns[$identity[1]] = $Matches[2]
        $returns[$identity[2]] = $Matches[3]
        $returns[$identity[3]] = $Matches[4]
        return [pscustomobject]@{
            Proc = $p
            SwAddress = $identity[1]
            Hw1Address = $identity[2]
            Hw2Address = $identity[3]
            WatchAddress = $identity[4]
            MainTid = [Convert]::ToUInt32($identity[5].Substring(2), 16)
            WorkerTid = [Convert]::ToUInt32($identity[6].Substring(2), 16)
            ImageBase = [Convert]::ToUInt32($Matches[1].Substring(2), 16)
            Returns = $returns
            SwGuess = $Matches[5]
        }
    } catch {
        try { if (-not $p.HasExited) { $p.Kill(); [void]$p.WaitForExit(1000) } } catch { }
        try { $p.Dispose() } catch { }
        throw
    }
}

function Start-Debugger([int]$targetId) {
    return Start-Owned $DebugExe "attach --debug $targetId" 'native debugger'
}

function Run-CLI([string]$arguments) {
    $p = Start-Owned $DebugExe $arguments 'read-only observer'
    try {
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(5000)) {
            throw "Observer timed out for '$arguments'"
        }
        if (-not $outTask.Wait(1000) -or -not $errTask.Wait(1000)) {
            throw "Observer output read timed out for '$arguments'"
        }
        return [pscustomobject]@{ Code = $p.ExitCode; Out = $outTask.Result; Err = $errTask.Result }
    } finally {
        try { if (-not $p.HasExited) { $p.Kill(); [void]$p.WaitForExit(1000) } } catch { }
        try { $p.Dispose() } catch { }
    }
}

function Send-Line($p, [string]$text) {
    if ($p.HasExited) { throw "Process already exited ($($p.ExitCode)) before sending '$text'" }
    $p.StandardInput.WriteLine($text)
    $p.StandardInput.Flush()
}

function Read-Line($p, [int]$timeoutMs, [string]$what) {
    $task = $p.StandardOutput.ReadLineAsync()
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    while ($true) {
        $remaining = [int][Math]::Ceiling(($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ($remaining -lt 0) { $remaining = 0 }
        if ($task.Wait($remaining)) { break }
        if ($p.HasExited) {
            throw "Process exited ($($p.ExitCode)) while waiting for ${what}: $(Get-StderrText $p)"
        }
        if ([DateTime]::UtcNow -ge $deadline) {
            throw "Timed out after $timeoutMs ms waiting for ${what}: $(Get-StderrText $p)"
        }
    }
    $line = $task.Result
    if ($null -eq $line) {
        [void]$p.WaitForExit(1000)
        throw "Process closed stdout while waiting for ${what} (exit=$($p.ExitCode)): $(Get-StderrText $p)"
    }
    return $line
}

function Read-Threads($debugger, [int]$timeoutMs = 5000) {
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    $tids = @()
    $selected = @()
    while ($true) {
        $remaining = [int][Math]::Ceiling(($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ($remaining -le 0) { throw 'Timed out reading threads output' }
        $line = Read-Line $debugger $remaining 'threads output'
        if ($line -eq 'end') { break }
        if ($line -match '^\* thread ([0-9]+)$') {
            $tid = [Convert]::ToUInt32($Matches[1], 10)
            $selected += $tid
            $tids += $tid
        } elseif ($line -match '^  thread ([0-9]+)$') {
            $tid = [Convert]::ToUInt32($Matches[1], 10)
            $tids += $tid
        } else {
            throw "Malformed threads line: '$line'"
        }
        if (@($tids | Where-Object { $_ -eq $tid }).Count -gt 1) {
            throw "Duplicate thread TID $tid in threads output"
        }
    }
    if ($tids.Count -eq 0) { throw 'Empty thread list' }
    if ($selected.Count -ne 1) { throw "Expected one selected thread, got $($selected.Count)" }
    return [pscustomobject]@{ Tids = $tids; Selected = $selected[0] }
}

function Sync-Threads($debugger) {
    Send-Line $debugger 'threads'
    return Read-Threads $debugger
}

function Command-Threads($debugger, [string]$command) {
    Send-Line $debugger $command
    return Sync-Threads $debugger
}

function Assert-RejectedCommand($debugger, [string]$command, $fixture) {
    Send-Line $debugger $command
    $errorLine = $debugger.StandardError.ReadLineAsync()
    if (-not $errorLine.Wait(5000)) { throw "No stderr response to '$command'" }
    if (-not ($errorLine.Result -match '\b(error|unknown|invalid|malformed|unrecognized|failed|usage)\b')) {
        throw "Expected a command diagnostic for '$command', got '$($errorLine.Result)'"
    }
    $state = Sync-Threads $debugger
    Assert-Threads $state @($fixture.MainTid, $fixture.WorkerTid) "after '$command'"
    if ($state.Selected -ne $fixture.MainTid) { throw "Lost thread selection after '$command'" }
}

function Assert-Threads($state, [uint32[]]$expected, [string]$what) {
    $tids = @($state.Tids)
    $got = @($tids | Sort-Object -Unique)
    $want = @($expected | Sort-Object -Unique)
    if ($got.Count -ne $tids.Count) { throw "Duplicate TIDs in $what" }
    if ($got.Count -lt $want.Count) {
        throw "Thread set mismatch in ${what}: got $($got -join ',') want $($want -join ',')"
    }
    foreach ($tid in $want) {
        if ($tid -notin $got) {
            throw "Thread set mismatch in ${what}: got $($got -join ',') want $($want -join ',')"
        }
    }
}

function Read-Stop {
    param($debugger, [string]$kind, [uint32]$tid, [string]$expectedAddress = '', [int]$timeoutMs = 8000)
    $line = Read-Line $debugger $timeoutMs "stop $kind on $tid"
    if (-not ($line -match '^stop (software|hardware|watch) thread ([0-9]+) address (0x[0-9a-f]{8})$')) {
        throw "Bad stop line: '$line'"
    }
    $gotKind = $Matches[1]
    $gotTid = [Convert]::ToUInt32($Matches[2], 10)
    $gotAddress = $Matches[3]
    if ($gotKind -ne $kind) { throw "Expected $kind stop, got '$line'" }
    if ($gotTid -ne $tid) { throw "Expected stop thread $tid, got '$line'" }
    if ($expectedAddress -and $gotAddress -ne $expectedAddress.ToLowerInvariant()) {
        throw "Expected stop address $expectedAddress, got '$line'"
    }
    return [pscustomobject]@{ Kind = $gotKind; Thread = $gotTid; Address = $gotAddress }
}

function Trigger-Stop {
    param($debugger, $child, [string]$childCommand, [string]$kind, [uint32]$tid, [string]$expectedAddress = '')
    Send-Line $debugger 'wait 5000'
    Send-Line $child $childCommand
    return Read-Stop $debugger $kind $tid $expectedAddress
}

function Read-Bt($debugger, $fixture, [string]$expectedTop = '', [int]$timeoutMs = 5000) {
    Send-Line $debugger 'bt'
    $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
    $frames = @()
    $foundGuess = $false
    while ($true) {
        $remaining = [int][Math]::Ceiling(($deadline - [DateTime]::UtcNow).TotalMilliseconds)
        if ($remaining -le 0) { throw 'Timed out reading backtrace output' }
        $line = Read-Line $debugger $remaining 'bt output'
        if ($line -eq 'end') { break }
        if (-not ($line -match '^#([0-9]+) (0x[0-9a-f]{8})(?: (.+)\+0x([0-9a-f]{1,8}))?( \[guess\])?$')) {
            throw "Malformed backtrace line: '$line'"
        }
        $index = [Convert]::ToInt32($Matches[1], 10)
        if ($index -ne $frames.Count) { throw "Non-contiguous backtrace line: '$line'" }
        $address = $Matches[2]
        $guess = [bool]$Matches[5]
        $offset = [long][Convert]::ToUInt32($address.Substring(2), 16) - $fixture.ImageBase
        if ($offset -ge 0 -and $offset -lt $imageSize) {
            if ($Matches[3] -ne 'debug32.exe' -or [Convert]::ToUInt32($Matches[4], 16) -ne $offset) {
                throw "Expected debug32.exe+0x$($offset.ToString('x')) in '$line'"
            }
        } elseif ($Matches[3] -eq 'debug32.exe') {
            throw "Frame outside the fixture attributed to debug32.exe: '$line'"
        }
        if ($guess -and ($index -eq 0 -or ($index -eq 1 -and $expectedTop))) {
            throw "Known frame marked as a guess: '$line'"
        }
        if ($index -gt 1 -and $address -eq $fixture.SwGuess -and $guess) { $foundGuess = $true }
        $frames += $address
    }
    if ($frames.Count -lt 2) { throw "Backtrace returned too few frames: $($frames -join ';')" }
    if ($expectedTop -and $frames[0] -ne $expectedTop.ToLowerInvariant()) {
        throw "Expected top frame $expectedTop, got $($frames -join ';')"
    }
    if ($expectedTop -and $frames[1] -ne $fixture.Returns[$expectedTop]) {
        throw "Expected #1 $($fixture.Returns[$expectedTop]), got $($frames -join ';')"
    }
    if ($expectedTop -eq $fixture.SwAddress -and -not $foundGuess) {
        throw "Missing frameless return $($fixture.SwGuess) [guess] in $($frames -join ';')"
    }
    return $frames
}

function Assert-WatchStop($stop, $fixture, [string[]]$frames) {
    if ($stop.Address -ne $fixture.WatchAddress -and $stop.Address -ne $frames[0]) {
        throw "Watch stop address $($stop.Address) matches neither watched address $($fixture.WatchAddress) nor PC $($frames[0])"
    }
}

function Continue-To-ChildOk($debugger, $child) {
    [void](Command-Threads $debugger 'continue')
    $line = Read-Line $child 5000 'child trigger completion'
    if ($line -ne 'ok') { throw "Bad child completion after continue: '$line'" }
}

function Child-Command($child, [string]$command, [string]$expected) {
    Send-Line $child $command
    $line = Read-Line $child 5000 "child response to '$command'"
    if ($line -ne $expected) { throw "Expected '$expected' for child '$command', got '$line'" }
}

function Complete-Cleanup($fixture, [string[]]$hwCommands, [string]$ending) {
    $child = $fixture.Proc
    if ($child.HasExited) { throw "Child exited ($($child.ExitCode)) after $ending" }
    if ($ending -notin 'running','waiting') {
        $line = Read-Line $child 5000 "in-flight completion after $ending"
        if ($line -ne 'ok') { throw "Bad in-flight response after ${ending}: '$line'" }
    }
    Child-Command $child 'w0 sw' 'ok'
    Child-Command $child 'w0 hw2' 'ok'
    if ($ending -eq 'detach') { Child-Command $child 'w1 hw1' 'ok' }
    Child-Command $child 'sw' 'ok'
    foreach ($hw in $hwCommands) { Child-Command $child $hw 'ok' }
    Child-Command $child 'p4' 'ok'
    Child-Command $child 'ack' 'ACK'
    Send-Line $child 'x'
    if (-not $child.WaitForExit(5000)) { throw "Target did not exit after $ending cleanup" }
    if ($child.ExitCode -ne 0) { throw "Target exited $($child.ExitCode) after $ending cleanup" }
}

function Close-Stdin($p) {
    try { $p.StandardInput.Close() } catch { }
}

function Wait-Exit($p, [int]$timeoutMs, [string]$what) {
    if (-not $p.WaitForExit($timeoutMs)) {
        throw "Timed out waiting for $what to exit: $(Get-StderrText $p)"
    }
    return $p.ExitCode
}

function Assert-NoExtraOutput($p) {
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    if ($out.Length -ne 0 -or $err.Length -ne 0) {
        throw "Unexpected debugger output: stdout='$out' stderr='$err'"
    }
}

function Close-Debugger($p) {
    if ($null -eq $p) { return }
    if (-not $p.HasExited) {
        Close-Stdin $p
        if (-not $p.WaitForExit(1000)) {
            try { $p.Kill() } catch { }
            [void]$p.WaitForExit(1000)
        }
    }
}

function Close-OwnedChild($p) {
    if ($null -eq $p) { return }
    if (-not $p.HasExited) {
        try { $p.StandardInput.WriteLine('x'); $p.StandardInput.Flush() } catch { }
        Close-Stdin $p
        if (-not $p.WaitForExit(1000)) {
            try { $p.Kill() } catch { }
            [void]$p.WaitForExit(1000)
        }
    }
}

function Invoke-CleanupCase([string]$ending, [string]$stopKind, [string]$hwName) {
    $fixture = Start-Fixture
    $debugger = $null
    $close = $null
    try {
        if ($ending -eq 'console') {
            $close = [Threading.EventWaitHandle]::new($false, 'ManualReset', "Local\SapphireConsoleClose-$($fixture.Proc.Id)")
            $debugger = Start-Owned (Resolve-Path .\console.exe).Path "$($fixture.Proc.Id)" 'isolated console'
        } else {
            $debugger = Start-Debugger $fixture.Proc.Id
        }
        $state = Sync-Threads $debugger
        $expected = @($fixture.MainTid, $fixture.WorkerTid)
        Assert-Threads $state $expected "$ending initial attach"
        $state = Command-Threads $debugger "thread $($fixture.MainTid)"
        if ($state.Selected -ne $fixture.MainTid) { throw "Could not select main thread for $ending" }
        $hwAddress = $fixture.Hw2Address
        if ($hwName -eq 'hw1') { $hwAddress = $fixture.Hw1Address }
        [void](Command-Threads $debugger "break $($fixture.SwAddress)")
        [void](Command-Threads $debugger "hbreak $hwAddress")
        [void](Command-Threads $debugger "watch $($fixture.WatchAddress) 4")
        if ($ending -eq 'command recovery') {
            # A parse failure while running must not leave the target suspended.
            Assert-RejectedCommand $debugger 'break not-an-address' $fixture
        }

        if ($stopKind -eq 'software') {
            [void](Trigger-Stop $debugger $fixture.Proc 'sw' 'software' $fixture.MainTid $fixture.SwAddress)
            [void](Read-Bt $debugger $fixture $fixture.SwAddress)
        } elseif ($stopKind -eq 'hardware') {
            [void](Trigger-Stop $debugger $fixture.Proc $hwName 'hardware' $fixture.MainTid $hwAddress)
            [void](Read-Bt $debugger $fixture $hwAddress)
        } elseif ($stopKind -eq 'watch') {
            $stop = Trigger-Stop $debugger $fixture.Proc 'p4' 'watch' $fixture.MainTid
            $frames = @(Read-Bt $debugger $fixture)
            Assert-WatchStop $stop $fixture $frames
        } elseif ($stopKind -eq 'running') {
            if ($ending -eq 'waiting') { Send-Line $debugger 'wait 60000' }
        } else {
            throw "Unknown stop kind $stopKind"
        }

        if ($ending -eq 'console') {
            [void]$close.Set()
        } elseif ($ending -eq 'running') {
            Send-Line $debugger 'detach'
        } elseif ($ending -eq 'quit') {
            Send-Line $debugger 'quit'
        } elseif ($ending -in 'eof','waiting') {
            Close-Stdin $debugger
        } elseif ($ending -eq 'command recovery') {
            foreach ($bad in 'bogus-command', 'detach extra') {
                Assert-RejectedCommand $debugger $bad $fixture
                [void](Read-Bt $debugger $fixture $fixture.SwAddress)
            }
            Continue-To-ChildOk $debugger $fixture.Proc
            [void](Trigger-Stop $debugger $fixture.Proc 'sw' 'software' $fixture.MainTid $fixture.SwAddress)
            [void](Read-Bt $debugger $fixture $fixture.SwAddress)
            Send-Line $debugger 'detach'
        } else {
            throw "Unknown cleanup ending $ending"
        }
        $debuggerExit = Wait-Exit $debugger 8500 "debugger $ending"
        if ($debuggerExit -ne 0) {
            throw "Debugger $ending exited ${debuggerExit}: $(Get-StderrText $debugger)"
        }
        Close-Stdin $debugger
        Assert-NoExtraOutput $debugger
        $debugger.Dispose()
        $debugger = $null
        $hwList = @($hwName)
        Complete-Cleanup $fixture $hwList $ending
        "PASS: $ending cleanup ($stopKind) preserved the child and its workers"
    } finally {
        if ($close) { $close.Dispose() }
        Close-Debugger $debugger
        if ($debugger) { $debugger.Dispose() }
        Close-OwnedChild $fixture.Proc
        $fixture.Proc.Dispose()
    }
}

# Main execution scenario: threads, both hardware slots, a newly-created worker,
# repeated software hits, watch sizes 1/2/4, deletion, and detach while stopped.
$fixture = Start-Fixture
$debugger = $null
try {
    $maps = Run-CLI "attach $($fixture.Proc.Id) maps"
    if ($maps.Code -ne 0 -or $maps.Out -notmatch '\[image\]') { throw 'Read-only observer maps failed' }
    $misplaced = Run-CLI "attach $($fixture.Proc.Id) --debug maps"
    if ($misplaced.Code -eq 0) { throw 'Accepted misplaced --debug opt-in' }

    $debugger = Start-Debugger $fixture.Proc.Id
    $state = Sync-Threads $debugger
    $expected = @($fixture.MainTid, $fixture.WorkerTid)
    Assert-Threads $state $expected 'initial attach'
    $state = Command-Threads $debugger "thread $($fixture.MainTid)"
    if ($state.Selected -ne $fixture.MainTid) { throw 'Could not select main thread' }

    [void](Command-Threads $debugger "break $($fixture.SwAddress)")
    [void](Command-Threads $debugger "hbreak $($fixture.Hw1Address)")
    [void](Command-Threads $debugger "hbreak $($fixture.Hw2Address)")

    # Main hits the first of two simultaneous hardware slots.
    [void](Trigger-Stop $debugger $fixture.Proc 'hw1' 'hardware' $fixture.MainTid $fixture.Hw1Address)
    [void](Read-Bt $debugger $fixture $fixture.Hw1Address)
    Continue-To-ChildOk $debugger $fixture.Proc

    # Worker hits the second hardware slot and gets its own selected-thread bt.
    [void](Trigger-Stop $debugger $fixture.Proc 'w0 hw2' 'hardware' $fixture.WorkerTid $fixture.Hw2Address)
    $state = Command-Threads $debugger "thread $($fixture.WorkerTid)"
    if ($state.Selected -ne $fixture.WorkerTid) { throw 'Could not select worker thread' }
    [void](Read-Bt $debugger $fixture $fixture.Hw2Address)
    Continue-To-ChildOk $debugger $fixture.Proc

    # Create a new worker while wait is active, then hit hw1 on the new thread.
    Send-Line $debugger 'wait 5000'
    Send-Line $fixture.Proc 'new'
    $newLine = Read-Line $fixture.Proc 5000 'new worker identity'
    if (-not ($newLine -match '^new=(0x[0-9a-f]{8})$')) { throw "Bad new worker identity: $newLine" }
    $newTid = [Convert]::ToUInt32($Matches[1].Substring(2), 16)
    Send-Line $fixture.Proc 'w1 hw1'
    $stop = Read-Stop $debugger 'hardware' $newTid $fixture.Hw1Address
    $state = Sync-Threads $debugger
    $expected = @($fixture.MainTid, $fixture.WorkerTid, $newTid)
    Assert-Threads $state $expected 'new worker stop'
    $state = Command-Threads $debugger "thread $newTid"
    if ($state.Selected -ne $newTid) { throw 'Could not select new worker thread' }
    [void](Read-Bt $debugger $fixture $fixture.Hw1Address)
    Continue-To-ChildOk $debugger $fixture.Proc

    # Software breakpoint repeats on main and worker.
    $state = Command-Threads $debugger "thread $($fixture.MainTid)"
    if ($state.Selected -ne $fixture.MainTid) { throw 'Could not reselect main thread' }
    [void](Trigger-Stop $debugger $fixture.Proc 'sw' 'software' $fixture.MainTid $fixture.SwAddress)
    [void](Read-Bt $debugger $fixture $fixture.SwAddress)
    [void](Command-Threads $debugger "delete $($fixture.SwAddress)")
    [void](Command-Threads $debugger "break $($fixture.SwAddress)")
    Continue-To-ChildOk $debugger $fixture.Proc
    [void](Trigger-Stop $debugger $fixture.Proc 'sw' 'software' $fixture.MainTid $fixture.SwAddress)
    [void](Read-Bt $debugger $fixture $fixture.SwAddress)
    Continue-To-ChildOk $debugger $fixture.Proc
    [void](Trigger-Stop $debugger $fixture.Proc 'w0 sw' 'software' $fixture.WorkerTid $fixture.SwAddress)
    $state = Command-Threads $debugger "thread $($fixture.WorkerTid)"
    if ($state.Selected -ne $fixture.WorkerTid) { throw 'Could not select worker at software stop' }
    [void](Read-Bt $debugger $fixture $fixture.SwAddress)
    [void](Command-Threads $debugger "delete $($fixture.SwAddress)")
    Continue-To-ChildOk $debugger $fixture.Proc

    # Deleted software breakpoint must not trap.
    Child-Command $fixture.Proc 'sw' 'ok'
    [void](Sync-Threads $debugger)

    # Re-arm software; exercise all watch sizes and their delete codes.
    [void](Command-Threads $debugger "break $($fixture.SwAddress)")
    $state = Command-Threads $debugger "thread $($fixture.MainTid)"
    if ($state.Selected -ne $fixture.MainTid) { throw 'Could not select main for watch tests' }
    foreach ($watch in @(@{ Size = 1; Code = 0; Write = 'p1' }, @{ Size = 2; Code = 1; Write = 'p2' }, @{ Size = 4; Code = 3; Write = 'p4' })) {
        [void](Command-Threads $debugger "watch $($fixture.WatchAddress) $($watch.Size)")
        $stop = Trigger-Stop $debugger $fixture.Proc $watch.Write 'watch' $fixture.MainTid
        $frames = @(Read-Bt $debugger $fixture)
        Assert-WatchStop $stop $fixture $frames
        [void](Command-Threads $debugger "delete-watch $($fixture.WatchAddress) 1")
        Continue-To-ChildOk $debugger $fixture.Proc
    }

    # Detach while stopped with software, both hardware slots, and a watch active.
    [void](Command-Threads $debugger "watch $($fixture.WatchAddress) 4")
    [void](Trigger-Stop $debugger $fixture.Proc 'sw' 'software' $fixture.MainTid $fixture.SwAddress)
    [void](Read-Bt $debugger $fixture $fixture.SwAddress)
    Send-Line $debugger 'detach'
    Close-Stdin $debugger
    $debuggerExit = Wait-Exit $debugger 5000 'debugger detach'
    if ($debuggerExit -ne 0) { throw "Debugger detach exited ${debuggerExit}: $(Get-StderrText $debugger)" }
    Assert-NoExtraOutput $debugger
    $debugger.Dispose()
    $debugger = $null
    $hwList = @('hw1', 'hw2')
    Complete-Cleanup $fixture $hwList 'detach'
    'PASS: detach while stopped restored breakpoints, both hardware slots and watch'
} finally {
    Close-Debugger $debugger
    if ($debugger) { $debugger.Dispose() }
    Close-OwnedChild $fixture.Proc
    $fixture.Proc.Dispose()
}

Invoke-CleanupCase 'running' 'running' 'hw2'
Invoke-CleanupCase 'waiting' 'running' 'hw1'
Invoke-CleanupCase 'quit' 'watch' 'hw1'
Invoke-CleanupCase 'console' 'hardware' 'hw2'
Invoke-CleanupCase 'eof' 'hardware' 'hw2'
Invoke-CleanupCase 'command recovery' 'software' 'hw1'
'PASS: native WOW64 debugger protocol, controlled threads, breakpoints, watches and cleanup'

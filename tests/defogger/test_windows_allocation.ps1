# Run beside defogger.exe and alloc32.exe. Only attach to the child started here.
$ErrorActionPreference = 'Stop'

function Start-Owned([string]$file, [string]$arguments) {
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo.FileName = (Resolve-Path $file).Path
    $p.StartInfo.Arguments = $arguments
    $p.StartInfo.UseShellExecute = $false
    $p.StartInfo.CreateNoWindow = $true
    $p.StartInfo.RedirectStandardInput = $true
    $p.StartInfo.RedirectStandardOutput = $true
    $p.StartInfo.RedirectStandardError = $true
    if (-not $p.Start()) { throw "Cannot launch $file" }
    return $p
}

function Send-Line($p, [string]$text) {
    $p.StandardInput.WriteLine($text)
    $p.StandardInput.Flush()
}

function Read-Line($p, [string]$what) {
    $task = $p.StandardOutput.ReadLineAsync()
    if (-not $task.Wait(8000)) { throw "Timed out waiting for $what" }
    if ($null -eq $task.Result) {
        [void]$p.WaitForExit(1000)
        throw "Closed stdout while waiting for $what (exit=$($p.ExitCode))"
    }
    return $task.Result
}

function Read-Address($what) {
    $line = Read-Line $child $what
    if ($line -notmatch '^0x[0-9a-f]{8}$') { throw "Bad ${what}: $line" }
    return [Convert]::ToUInt32($line.Substring(2), 16)
}

function Assert-Ack($command) {
    $line = Read-Line $child "completion of '$command'"
    if ($line -ne 'ok') { throw "Unexpected reply to '$command': $line" }
}

function Invoke-Child($command) {
    Send-Line $child $command
    if ($command -eq 'v') { $via = Read-Address 'outer return PC' }
    Assert-Ack $command
    if ($command -eq 'v') { return $via }
}

# Silent debugger commands must finish before the next child request. Use a
# threads round trip as a barrier and require the original child thread.
function Sync-Debugger([string[]]$commands) {
    foreach ($command in $commands) { Send-Line $debugger $command }
    Send-Line $debugger 'threads'
    $found = $false
    while (($line = Read-Line $debugger 'threads') -ne 'end') {
        if ($line -notmatch '^[* ] thread ([0-9]+)$') { throw "Unexpected threads output: $line" }
        if ([uint32]$Matches[1] -eq $mainTid) { $found = $true }
    }
    if (-not $found) { throw "Missing main thread $mainTid after $commands" }
}

# Each expected group is count:bytes. Verify caller offsets against the actual
# image base, independent of ASLR, and check the summary against the rows.
function Assert-Report([string[]]$groups = @(), [uint32]$via = 0, [int]$failures = 0) {
    Send-Line $debugger 'allocation report'
    $callers = @{}
    $previous = [uint64]::MaxValue
    $live = $bytes = 0
    while (($line = Read-Line $debugger 'allocation report') -like 'caller=*') {
        if ($line -notmatch '^caller=(0x[0-9a-f]{8}) alloc32\.exe\+0x([0-9a-f]{1,8}) count=(\d+) bytes=(\d+)(?: via=0x([0-9a-f]{1,8})(?: .*)?)?$') {
            throw "Bad allocation group: $line"
        }
        $pc = [Convert]::ToUInt32($Matches[1].Substring(2), 16)
        $offset = [Convert]::ToUInt32($Matches[2], 16)
        if ($offset -ge $imageSize -or $imageBase + $offset -ne $pc) { throw "Bad caller offset: $line" }
        if ([bool]$Matches[5] -ne [bool]$via -or ($via -and [Convert]::ToUInt32($Matches[5], 16) -ne $via)) {
            throw "Wrong outer caller (expected $via): $line"
        }
        $group = "$($Matches[3]):$($Matches[4])"
        if ($group -notin $groups -or $callers.ContainsValue($Matches[1])) { throw "Unexpected group: $line" }
        $callers.Add($group, $Matches[1])
        $live += [int]$Matches[3]
        if ([uint64]$Matches[4] -gt $previous) { throw "Unsorted report: $line" }
        $previous = [uint64]$Matches[4]
        $bytes += [int]$Matches[4]
    }
    if ($callers.Count -ne $groups.Count) { throw "Expected groups [$groups], got [$($callers.Keys)]" }
    $summary = "live=$live bytes=$bytes pending=0 dropped=0 failures=$failures"
    if ($line -ne $summary) { throw "Expected '$summary', got '$line'" }
    if ((Read-Line $debugger 'coverage') -notlike '*NtAllocateVirtualMemoryEx and mapped files are not tracked*') { throw 'Missing coverage note' }
    if ((Read-Line $debugger 'report terminator') -ne 'end') { throw 'Missing report terminator' }
    return $callers
}

function Assert-Failure([int]$size = 16384) {
    $line = Read-Line $debugger 'allocation failure'
    if ($line -notmatch "^allocation failure: .*\brequested=$size\b") { throw "Bad failure: $line" }
    $index = 0
    while (($line = Read-Line $debugger 'failure backtrace') -ne 'end') {
        if ($line -notmatch '^#(\d+) (0x[0-9a-f]{8})(?: .*)?$' -or [int]$Matches[1] -ne $index) {
            throw "Bad failure frame: $line"
        }
        if ($size -eq 16384 -and $index -eq 0 -and $Matches[2] -ne $vmCaller) { throw "Expected failure at $vmCaller, got $line" }
        ++$index
    }
    if ($index -lt 2) { throw 'Missing failure backtrace' }
}

function Assert-Exit($p) {
    if (-not $p.WaitForExit(5000)) { throw "Timed out waiting for $($p.StartInfo.FileName) to exit" }
    $out = $p.StandardOutput.ReadToEnd()
    if ($p.ExitCode -ne 0 -or $out) { throw "Exit $($p.ExitCode) from $($p.StartInfo.FileName), stdout: $out" }
}

function Close-Owned($p) {
    if (-not $p) { return }
    try { $p.StandardInput.Close() } catch { }
    if (-not $p.WaitForExit(1000)) {
        try { $p.Kill() } catch { }
        [void]$p.WaitForExit(1000)
    }
    $p.Dispose()
}

$pe = [IO.File]::ReadAllBytes((Resolve-Path .\alloc32.exe).Path)
$imageSize = [BitConverter]::ToUInt32($pe, [BitConverter]::ToInt32($pe, 0x3c) + 24 + 56)
$child = $debugger = $null
try {
    $child = Start-Owned 'alloc32.exe' ''
    $imageBase = Read-Address 'image base'
    $mainTid = Read-Address 'main thread ID'
    $debugger = Start-Owned 'defogger.exe' "attach --debug $($child.Id)"
    $stderr = $debugger.StandardError.ReadToEndAsync()
    Sync-Debugger

    # At depth one the only caller is the fixture itself. Reset must remove
    # the case-insensitive exclusion before the normal attribution checks.
    Sync-Debugger @('allocation skip ALLOC32.EXE', 'allocation min 1024', 'allocation start heap')
    Invoke-Child 'h'
    Send-Line $debugger 'allocation report'
    if ((Read-Line $debugger 'skipped caller') -ne 'caller=unknown count=2 bytes=3072') { throw 'Unexpected skipped caller' }
    if ((Read-Line $debugger 'summary') -ne 'live=2 bytes=3072 pending=0 dropped=0 failures=0') { throw 'Wrong skipped totals' }
    if ((Read-Line $debugger 'coverage') -notlike '*NtAllocateVirtualMemoryEx and mapped files are not tracked*') { throw 'Missing coverage note' }
    if ((Read-Line $debugger 'report terminator') -ne 'end') { throw 'Missing report terminator' }
    Invoke-Child 'f'
    Sync-Debugger @('allocation reset')

    # Exactly the 1024 and 2048 byte requests survive the inclusive threshold.
    Sync-Debugger @('allocation min 1024', 'allocation start heap')
    Invoke-Child 'h'
    $allocated = Assert-Report @('2:3072')
    Invoke-Child 'r'
    $resized = Assert-Report @('1:1024', '1:1536')
    if ($allocated['2:3072'] -ne $resized['1:1024']) { throw 'Reallocation changed the unrelated caller' }
    Sync-Debugger @('allocation fail log')
    Invoke-Child 'b'
    Assert-Failure 1048576
    [void](Assert-Report @('1:1024', '1:1536') -failures 1)
    Invoke-Child 's'
    [void](Assert-Report @('1:1024') -failures 1)
    Invoke-Child 'f'
    [void](Assert-Report -failures 1)
    Sync-Debugger @('allocation stop','allocation start heap')
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Invoke-Child 'm'
    $clock.Stop()
    "WOW64: 512 tracked allocations on two workers in $($clock.ElapsedMilliseconds) ms"
    [void](Assert-Report @('512:524288'))
    Invoke-Child 'm'
    [void](Assert-Report)
    Sync-Debugger @('allocation stop')
    # Race a stop with fresh debug events. The same workers must run after
    # the probes are removed even when some calls were still in flight.
    for ($i = 0; $i -lt 4; ++$i) {
        Sync-Debugger @('allocation start heap')
        Send-Line $child 'm'
        Sync-Debugger @('allocation stop')
        Assert-Ack 'm'
        Invoke-Child 'm'
    }
    Sync-Debugger @('allocation reset')
    Invoke-Child 'h'
    [void](Assert-Report)
    Invoke-Child 'f'

    Sync-Debugger @('allocation reset', 'allocation min 0', 'allocation depth 2', 'allocation fail log', 'allocation start vm')
    $via = Invoke-Child 'v'
    $vmCaller = (Assert-Report @('2:12288') -via $via)['2:12288']
    Invoke-Child 'c'
    [void](Assert-Report @('2:12288') -via $via)
    Invoke-Child 'e' # Log mode must resume without a continue command.
    Assert-Failure
    [void](Assert-Report @('2:12288') -via $via -failures 1)
    Invoke-Child 'u'
    [void](Assert-Report -failures 1)
    Sync-Debugger @('allocation stop', 'allocation reset')
    [void](Assert-Report)

    Sync-Debugger @('allocation depth 2', 'allocation fail stop', 'allocation start vm')
    Send-Line $debugger 'wait 5000'
    Send-Line $child 'e'
    Assert-Failure
    $stop = Read-Line $debugger 'allocation stop'
    if ($stop -ne "stop allocation thread $mainTid address $vmCaller") { throw "Unexpected stop: $stop" }
    Sync-Debugger @('continue')
    Assert-Ack 'e'
    [void](Assert-Report -failures 1)

    # Leave tracking active at detach, then reuse both entry and return sites.
    Send-Line $debugger 'detach'
    Assert-Exit $debugger
    if ($stderr.Result) { throw 'Unexpected debugger stderr' }
    [void](Invoke-Child 'v')
    Invoke-Child 'u'
    Invoke-Child 'e'
    Invoke-Child 'm'
    Invoke-Child 'm'
    Send-Line $child 'x'
    Assert-Exit $child
    'PASS: WOW64 heap and VM caller groups, filtering, reallocation, failure policies and detach'
} finally {
    Close-Owned $debugger
    Close-Owned $child
    if ($stderr -and $stderr.Wait(1000) -and $stderr.Result) { Write-Warning $stderr.Result }
}

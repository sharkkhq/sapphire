# Run from the directory populated by tests/defogger/test_issue308.sh.
$ErrorActionPreference = 'Stop'
$row = '^([0-9a-f]{8,9})-([0-9a-f]{8,9}) [r-][w-][x-][ps] [0-9a-f]{8} [0-9a-f]{2}:[0-9a-f]{2} [0-9]+ (.+)$'

function Start-Child {
    $child = New-Object System.Diagnostics.Process
    $child.StartInfo.FileName = (Resolve-Path .\maps32.exe).Path
    $child.StartInfo.UseShellExecute = $false
    $child.StartInfo.RedirectStandardInput = $true
    $child.StartInfo.RedirectStandardOutput = $true
    $child.StartInfo.CreateNoWindow = $true
    if (-not $child.Start()) { throw 'Cannot launch WOW64 maps fixture' }
    $line = $child.StandardOutput.ReadLine()
    if ($line -notmatch '^image=0x([0-9a-f]{8}) heap=0x([0-9a-f]{8}) stack=0x([0-9a-f]{8}) worker=0x([0-9a-f]{8}) private=0x([0-9a-f]{8})$') {
        $child.Dispose()
        throw "Bad fixture addresses: $line"
    }
    return [pscustomobject]@{
        Proc = $child
        Image = [Convert]::ToUInt64($Matches[1], 16)
        Heap = [Convert]::ToUInt64($Matches[2], 16)
        Stack = [Convert]::ToUInt64($Matches[3], 16)
        Worker = [Convert]::ToUInt64($Matches[4], 16)
        Private = [Convert]::ToUInt64($Matches[5], 16)
    }
}

function Send-Char($c, [string]$s) {
    $c.Proc.StandardInput.Write($s)
    $c.Proc.StandardInput.Flush()
}

function Enter-Mode($c, [string]$mode) {
    Send-Char $c $mode
    $ready = $c.Proc.StandardOutput.ReadLine()
    if ($ready -ne 'ready') { throw "Fixture did not enter mode $mode : $ready" }
}

function Close-Child($c) {
    if (-not $c.Proc.HasExited) {
        Send-Char $c 'x'
        if (-not $c.Proc.WaitForExit(5000)) {
            $c.Proc.Kill()
            $c.Proc.Dispose()
            throw 'Fixture did not exit after restore'
        }
    }
    $code = $c.Proc.ExitCode
    $c.Proc.Dispose()
    if ($code) { throw "Fixture exit code $code" }
}

function Get-Maps($c) {
    $out = @(.\defogger-windows.exe attach $c.Proc.Id maps)
    if ($LASTEXITCODE) { throw 'maps failed' }
    return $out
}

function Assert-MapRows([string[]]$map) {
    if ($map.Count -lt 10) { throw "Too few map rows: $($map.Count)" }
    foreach ($l in $map) {
        if ($l -notmatch $row) { throw "Bad maps row: $l" }
        if ($l -match '[^\x20-\x7e]') { throw "Non-ASCII maps row: $l" }
    }
}

function Get-Label([string[]]$rows, [uint64]$address) {
    foreach ($l in $rows) {
        $m = [regex]::Match($l, $row)
        $s = [Convert]::ToUInt64($m.Groups[1].Value, 16)
        $e = [Convert]::ToUInt64($m.Groups[2].Value, 16)
        if ($address -ge $s -and $address -lt $e) { return $m.Groups[3].Value }
    }
    return $null
}

function Count-Label([string[]]$rows, [string]$label) {
    return @($rows | Where-Object { $_.EndsWith(' ' + $label) }).Count
}

function Has-Row([string[]]$rows, [string]$pattern) {
    return @($rows | Where-Object { $_ -match $pattern }).Count -gt 0
}

function Assert-No-Paths([string[]]$map) {
    if (Has-Row $map ' [A-Za-z]:\\') { throw 'Unexpected DLL path after loader fallback' }
}

# Base fixture: DLL paths, heap, two stacks, private mapping, and fallbacks.
$base = Start-Child
try {
    $map = @(Get-Maps $base)
    Assert-MapRows $map
    [IO.File]::WriteAllLines((Join-Path $pwd 'child308.maps'), [string[]]$map, [Text.Encoding]::ASCII)
    if ((Get-Label $map $base.Heap) -ne '[heap]') { throw "Heap address $('0x{0:x8}' -f $base.Heap) is not [heap]" }
    if ((Get-Label $map $base.Stack) -ne '[stack]') { throw "Main stack address $('0x{0:x8}' -f $base.Stack) is not [stack]" }
    if ((Get-Label $map $base.Worker) -ne '[stack]') { throw "Worker stack address $('0x{0:x8}' -f $base.Worker) is not [stack]" }
    if ((Get-Label $map $base.Private) -ne '[private]') { throw "VirtualAlloc address $('0x{0:x8}' -f $base.Private) is not [private]" }
    $childPath = (Resolve-Path .\maps32.exe).Path
    $imageLabel = Get-Label $map $base.Image
    if (-not $imageLabel.EndsWith($childPath, [StringComparison]::OrdinalIgnoreCase)) { throw "Image base label is $imageLabel" }
    if ((Count-Label $map '[stack]') -lt 2) { throw 'Expected at least two [stack] rows' }
    if ((Count-Label $map '[heap]') -lt 1) { throw 'Missing [heap] rows' }
    $dlls = @($map | Where-Object { $_ -match ' [A-Za-z]:\\.*\.dll$' })
    if ($dlls.Count -lt 2) { throw 'Missing DLL file paths' }
    if (-not ($dlls | Where-Object { $_ -match '(?i)\\ntdll\.dll$' })) { throw 'Missing ntdll.dll path' }
    if ((Count-Label $map '[image]') -lt 1) { throw 'Missing [image] fallback' }
    if ((Count-Label $map '[free]') -lt 1) { throw 'Missing [free] rows' }
    if ($base.Proc.HasExited) { throw 'Observer terminated the target' }
    Close-Child $base
    $base = $null
    "PASS: native WOW64 maps base labels, $($map.Count) rows"
} finally {
    if ($base) { Close-Child $base }
}

# Duplicate stack range from two distinct TIDs must not be trusted.
$c = Start-Child
try {
    Enter-Mode $c 's'
    $map = @(Get-Maps $c)
    Assert-MapRows $map
    if ((Get-Label $map $c.Stack) -ne '[private]') { throw 'Ambiguous duplicate stack was not [private]' }
    if ((Get-Label $map $c.Worker) -ne '[private]') { throw 'Ambiguous duplicate worker stack was not [private]' }
    if ((Count-Label $map '[stack]') -ne 0) { throw 'Duplicate TID stack ranges were trusted' }
    if ($c.Proc.HasExited) { throw 'Observer terminated duplicate-stack target' }
} finally {
    Close-Child $c
}

# Duplicate image base with a non-ASCII and an unreadable loader path.
foreach ($mode in 'd', 'u') {
    $c = Start-Child
    try {
        Enter-Mode $c $mode
        $map = @(Get-Maps $c)
        Assert-MapRows $map
        if ((Get-Label $map $c.Image) -ne '[image]') { throw "Duplicate image base ($mode) was not [image]" }
        if (Has-Row $map '(?i)maps32\.exe') { throw "Duplicate image base ($mode) emitted a DLL path" }
        if (-not (Has-Row $map '(?i)\\ntdll\.dll$')) { throw "Duplicate image base ($mode) lost unrelated DLL paths" }
    } finally {
        Close-Child $c
    }
}

# Module name length/span validation (MaximumLength and 4 GiB buffer span).
foreach ($mode in 'm', 'n') {
    $c = Start-Child
    try {
        Enter-Mode $c $mode
        $map = @(Get-Maps $c)
        Assert-MapRows $map
        if ((Get-Label $map $c.Image) -ne '[image]') { throw "Invalid module name ($mode) was not [image]" }
        if (Has-Row $map '(?i)maps32\.exe') { throw "Invalid module name ($mode) emitted a DLL path" }
        if (-not (Has-Row $map '(?i)\\ntdll\.dll$')) { throw "Invalid module name ($mode) lost unrelated DLL paths" }
    } finally {
        Close-Child $c
    }
}

# Cyclic and incomplete/cross-4 GiB loader traversal must discard all names.
foreach ($mode in 'c', 'i') {
    $c = Start-Child
    try {
        Enter-Mode $c $mode
        $map = @(Get-Maps $c)
        Assert-MapRows $map
        Assert-No-Paths $map
        if ((Get-Label $map $c.Image) -ne '[image]') { throw "Broken loader ($mode) was not [image]" }
        if ((Count-Label $map '[free]') -lt 1) { throw "Broken loader ($mode) lost base map rows" }
    } finally {
        Close-Child $c
    }
}

# Huge or invalid heap-array metadata must not allocate or hang; ProcessHeap
# is also cleared in these modes so heap regions conservatively stay private.
foreach ($mode in 'h', 'H') {
    $c = Start-Child
    try {
        Enter-Mode $c $mode
        $map = @(Get-Maps $c)
        Assert-MapRows $map
        if ((Get-Label $map $c.Heap) -ne '[private]') { throw "Invalid heap metadata ($mode) was not [private]" }
        if ((Count-Label $map '[heap]') -ne 0) { throw "Invalid heap metadata ($mode) emitted [heap]" }
        if ((Get-Label $map $c.Image) -eq '[image]') { throw "Invalid heap metadata ($mode) broke unrelated image labels" }
        if ((Count-Label $map '[free]') -lt 1) { throw "Invalid heap metadata ($mode) lost base map rows" }
    } finally {
        Close-Child $c
    }
}

"PASS: native WOW64 maps synthetic ambiguity, span, loader and heap regressions"

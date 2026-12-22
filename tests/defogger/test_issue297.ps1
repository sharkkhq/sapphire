# Run from the directory populated by tests/defogger/test_issue297.sh.
$ErrorActionPreference = 'Stop'
$child = New-Object System.Diagnostics.Process
$child.StartInfo.FileName = (Resolve-Path .\child32.exe).Path
$child.StartInfo.UseShellExecute = $false
$child.StartInfo.RedirectStandardInput = $true
$child.StartInfo.RedirectStandardOutput = $true
$child.StartInfo.CreateNoWindow = $true
if (-not $child.Start()) { throw 'Cannot launch WOW64 fixture' }
try {
    $address = $child.StandardOutput.ReadLine()
    if ($address -notmatch '^0x[0-9a-f]{8}$') { throw "Bad target address: $address" }
    $id = $child.Id
    $map = .\defogger-windows.exe attach $id maps
    if ($LASTEXITCODE -or !($map -match '\[image\]') -or !($map -match '\[free\]')) { throw 'Missing maps' }
    [IO.File]::WriteAllLines((Join-Path $pwd 'child.maps'), [string[]]$map, [Text.Encoding]::ASCII)
    $data = .\defogger-windows.exe attach $id read $address 6
    if ($LASTEXITCODE -or $data -ne '53 61 70 00 ff 19') { throw "Wrong bytes: $data" }
    $series = @("read $address 2", "read $address 3", 'detach') | .\defogger-windows.exe attach $id
    if ($LASTEXITCODE -or ($series -join ';') -ne '53 61;53 61 70') { throw "Bad session: $series" }
    $single = "read $address 1" | .\defogger-windows.exe attach $id
    if ($LASTEXITCODE -or $single -ne '53') { throw 'EOF did not cleanly close the session' }
    .\defogger-windows.exe attach $id read 0xffffffff 2
    if (!$LASTEXITCODE) { throw 'Accepted wrapping 32-bit range' }
    .\defogger-windows.exe attach $id read 0 1
    if (!$LASTEXITCODE) { throw 'Read an inaccessible page' }
    .\defogger-windows.exe attach $id read 0x100000000 1
    if (!$LASTEXITCODE) { throw 'Accepted an address outside WOW64' }
    if ($child.HasExited) { throw 'Debugger terminated the target' }
    $child.StandardInput.WriteLine('x')
    if (!$child.WaitForExit(5000) -or $child.ExitCode) { throw 'Target failed after detach' }
    "PASS: native WOW64, $($map.Count) regions, exact byte reads, detach, bounds and continued execution"
} finally {
    if (!$child.HasExited) { $child.StandardInput.Close(); $child.WaitForExit(5000) | Out-Null }
    $child.Dispose()
}

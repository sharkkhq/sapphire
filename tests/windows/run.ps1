# Run from the local test directory created by stage.sh on a Windows x64 host.
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitOperatingSystem) { throw 'A 64-bit Windows host is required' }
Push-Location i386
try {
    foreach ($dll in 'direct.dll', 'definition.dll', 'gnu.dll', 'mingw.dll') {
        if (!(Test-Path $dll) -and $dll -in 'gnu.dll', 'mingw.dll') { continue }
        # Windows can retain an image mapping briefly after process exit.
        # Never overwrite the preceding case's DLL while it is still mapped.
        $case = New-Item -ItemType Directory -Path ([guid]::NewGuid().ToString('N'))
        Copy-Item $dll (Join-Path $case.FullName 'api.dll')
        Copy-Item .\load.exe, .\imports.dll $case.FullName
        Push-Location $case.FullName
        try {
            .\load.exe
            if ($LASTEXITCODE) { throw "Win32 loader failed on $dll, exit $LASTEXITCODE" }
        } finally { Pop-Location }
        "PASS: $dll, 10,000 calls per return shape"
    }
} finally { Pop-Location }
function Test-I386Library([string]$module, [string]$caller) {
    Push-Location "i386-$module"
    $writer = $null
    try {
        $info = New-Object Diagnostics.ProcessStartInfo (Resolve-Path $caller).Path
        $info.UseShellExecute = $false
        $info.WorkingDirectory = (Get-Location).Path
        if ($module -eq 'lock') { $info.Arguments = '--interop' }
        if ($module -eq 'async') {
            # Keep a writer open in this process and mark a separate file read-only.
            $path = Join-Path $info.WorkingDirectory 'live.log'
            $writer = [IO.File]::Open($path, 'Create', 'Write', 'ReadWrite')
            $writer.WriteByte(65)
            $writer.Flush()
            $blocked = Join-Path $info.WorkingDirectory 'readonly.log'
            [IO.File]::WriteAllText($blocked, 'old')
            [IO.File]::SetAttributes($blocked, [IO.FileAttributes]::ReadOnly)
            $info.Arguments = '--interop'
        }
        $p = [Diagnostics.Process]::Start($info)
        if (!$p.WaitForExit(60000)) { $p.Kill(); throw "i386 $module timeout" }
        if ($p.ExitCode) { throw "i386 $module failed with exit $($p.ExitCode)" }
        "PASS: i386 $module native C caller"
    } finally {
        if ($writer) {
            $writer.Dispose()
            if ($blocked -and (Test-Path $blocked)) { [IO.File]::SetAttributes($blocked, [IO.FileAttributes]::Normal) }
        }
        Pop-Location
    }
}
Test-I386Library heap heap_test.exe
Test-I386Library net win32_caller.exe
Test-I386Library lock lock32_caller.exe
Test-I386Library proc caller.exe
Test-I386Library async async_file_caller.exe
Expand-Archive .\defogger.zip -DestinationPath .\package -Force
$sum = ((Get-Content .\package\SHA256SUMS -Raw) -split '\s+')[0]
if ($sum -ne (Get-FileHash .\package\defogger.exe -Algorithm SHA256).Hash) { throw 'Windows release checksum mismatch' }
Copy-Item -Force .\package\defogger.exe .\observer\defogger.exe
Push-Location observer
try {
    & .\test_windows_wb.ps1
    & .\test_issue297.ps1
    & .\test_issue309.ps1
    & .\test_issue308.ps1
    & .\test_windows_debug.ps1
    & .\test_windows_allocation.ps1
} finally { Pop-Location }
.\net-bind.exe
if ($LASTEXITCODE) { throw "Win64 TCP bind failed at step $LASTEXITCODE" }
.\net-dns.exe
if ($LASTEXITCODE) { throw "Win64 DNS failed at step $LASTEXITCODE" }
& .\run_async_file_win64.ps1 -Exe .\async-file.exe
.\lock.exe
if ($LASTEXITCODE) { throw "Win64 process lock failed: $LASTEXITCODE" }
Remove-Item detached-child.txt -ErrorAction SilentlyContinue
.\detached.exe
if ($LASTEXITCODE) { throw "Win64 detached launch failed: $LASTEXITCODE" }
if (Test-Path detached-child.txt) {
    if ((Get-Content detached-child.txt -Raw) -ne "child`r`nchild`r`n") { throw 'Unexpected detached child count' }
    'PASS: detached launches with default and inherited handles, then job denial'
} else { 'PASS: host job denies breakaway (denial path only)' }
& .\atomic_file.ps1
exit 0

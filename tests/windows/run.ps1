# Run from the local test directory created by stage.sh on a Windows x64 host.
$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitOperatingSystem) { throw 'A 64-bit Windows host is required' }
Push-Location i386
try {
    foreach ($dll in 'direct.dll', 'definition.dll', 'gnu.dll', 'mingw.dll') {
        if (!(Test-Path $dll) -and $dll -in 'gnu.dll', 'mingw.dll') { continue }
        Copy-Item -Force $dll api.dll
        .\load.exe
        if ($LASTEXITCODE) { throw "Win32 loader failed on $dll, exit $LASTEXITCODE" }
        "PASS: $dll, 10,000 calls per return shape"
    }
} finally { Pop-Location }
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

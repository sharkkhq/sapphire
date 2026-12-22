$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path .\atomic.exe).Path
$dir = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid()))
Push-Location $dir.FullName
try {
    $target = Join-Path $dir.FullName 'status.bin'
    foreach ($delete in $false, $true) {
        if ($delete) { Set-Content delete.flag '' }
        [IO.File]::WriteAllText($target, 'old-content')
        foreach ($release in $false, $true) {
            if ($release) { Set-Content wait.flag '' }
            $reader = [IO.File]::Open($target, 'Open', 'Read', 'ReadWrite')
            try {
                $watch = [Diagnostics.Stopwatch]::StartNew()
                $info = New-Object Diagnostics.ProcessStartInfo $exe
                $info.UseShellExecute = $false
                $info.WorkingDirectory = $dir.FullName
                $child = [Diagnostics.Process]::Start($info)
                if ($release) {
                    if ($child.WaitForExit(125)) { throw 'Writer exited before reader released the file' }
                    $reader.Dispose()
                }
                if (!$child.WaitForExit(6000)) { $child.Kill(); throw 'Sharing retry did not terminate' }
                if ($release) {
                    if ($child.ExitCode -ne 0) { throw "Retry after release: $($child.ExitCode)" }
                    Remove-Item wait.flag
                } else {
                    if ($child.ExitCode -ne 3 -or $watch.ElapsedMilliseconds -lt 130) {
                        throw "Expected bounded timeout: exit $($child.ExitCode) after $($watch.ElapsedMilliseconds) ms"
                    }
                    if ([IO.File]::ReadAllText($target) -ne 'old-content') { throw 'Failed operation changed the destination' }
                }
            } finally { $reader.Dispose() }
            if (Get-ChildItem -Force | Where-Object Name -NotIn 'status.bin','delete.flag') { throw 'Leaked temporary file' }
        }
        if ($delete) {
            if (Test-Path $target) { throw 'Delete did not remove the destination' }
        } elseif ([IO.File]::ReadAllText($target) -ne 'new-content-longer') { throw 'Replacement was incomplete' }
    }
    'PASS: Windows replace and delete while a separate reader denies delete sharing, expiry and retry'
} finally {
    Pop-Location
    Remove-Item -Recurse -Force $dir.FullName
}

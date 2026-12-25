# Native Windows bootstrap, matching the Unix Makefile's fixed-point gate.
$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    $arch = $env:PROCESSOR_ARCHITEW6432
    if (!$arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
    switch ($arch) {
        'ARM64' { $name = 'sapphire-win64_a64.exe'; $target = @('-t', 'win64_a64') }
        'AMD64' { $name = 'sapphire-win64_x64.exe'; $target = @('-t', 'sysv_x64', '-D', 'SAP_WINDOWS_X64') }
        default { throw "Unsupported Windows host: $arch" }
    }
    $seed = Join-Path 'bootstrap' $name
    $entry = @(Get-Content bootstrap/SHA256SUMS | Where-Object { $_.EndsWith("  $name") })
    $digest = (Get-FileHash $seed -Algorithm SHA256).Hash
    if ($entry.Count -ne 1 -or $entry[0] -ne "$digest  $name") {
        throw "Invalid bootstrap checksum for $seed"
    }
    $id = [guid]::NewGuid().ToString('N')
    $first = ".\sapphire.$id.s1.exe"
    $second = ".\sapphire.$id.s2.exe"
    try {
        & ".\$seed" build @target src\sapphire.asm -o $first
        if ($LASTEXITCODE) { throw "Stage 1 failed ($LASTEXITCODE)" }
        & $first build @target src\sapphire.asm -o $second
        if ($LASTEXITCODE) { throw "Stage 2 failed ($LASTEXITCODE)" }
        if ((Get-FileHash $first).Hash -ne (Get-FileHash $second).Hash) {
            throw "Windows $arch bootstrap did not reach a fixed point"
        }
        Move-Item -LiteralPath $second -Destination .\sapphire.exe -Force
    } finally {
        foreach ($file in $first, $second) {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        }
    }
} finally { Pop-Location }

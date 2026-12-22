param([Parameter(Mandatory=$true)][string]$Exe)
$ErrorActionPreference = 'Stop'
$name = 'sapphire-async-' + [guid]::NewGuid().ToString('N')
$dir = Join-Path $env:TEMP $name
New-Item -ItemType Directory -Path $dir | Out-Null
$child = $null
$server = [IO.Pipes.NamedPipeServerStream]::new($name, [IO.Pipes.PipeDirection]::Out, 1,
    [IO.Pipes.PipeTransmissionMode]::Byte, [IO.Pipes.PipeOptions]::Asynchronous)
try {
    $connection = $server.BeginWaitForConnection($null, $null)
    $arguments = '--src "{0}\src.bin" --dst "{0}\dst.bin" --copy "{0}\copy.bin" --pipe \\.\pipe\{1}' -f $dir, $name
    $options = [Diagnostics.ProcessStartInfo]::new((Resolve-Path $Exe).Path, $arguments)
    $options.UseShellExecute = $false
    $options.CreateNoWindow = $true
    $child = [Diagnostics.Process]::Start($options)
    if (!$connection.AsyncWaitHandle.WaitOne(12000)) {
        if ($child.HasExited) { throw "Async file fixture exited before pipe open: $($child.ExitCode)" }
        throw 'Async file worker did not connect'
    }
    $server.EndWaitForConnection($connection)
    # The fixture abandons the job after 20 ms and protects the caller's pages.
    Start-Sleep -Milliseconds 250
    $bytes = [Text.Encoding]::ASCII.GetBytes('late!')
    $server.Write($bytes, 0, $bytes.Length)
    $server.Dispose()
    if (!$child.WaitForExit(10000) -or $child.ExitCode) { throw "Async file fixture failed: $($child.ExitCode)" }
    if ((Get-FileHash "$dir\dst.bin").Hash -ne (Get-FileHash "$dir\copy.bin").Hash) { throw 'Copy mismatch' }
    'PASS: late completion after abandonment of a Windows named-pipe read'
} finally {
    $server.Dispose()
    if ($child -and !$child.HasExited) { $child.Kill(); $child.WaitForExit() }
    Remove-Item -Recurse -Force $dir
}

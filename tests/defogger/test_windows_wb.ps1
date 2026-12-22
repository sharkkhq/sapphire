# Native Win64 workbench smoke test. Run from the staged observer directory.
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path .\defogger.exe).Path
function Invoke-Text {
    param([string[]]$Arguments, $InputText = $null)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = ($null -ne $InputText)
    $quoted = foreach ($a in $Arguments) {
        if ($a -match '[\s"]') { '"' + ($a -replace '([\\]*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' } else { $a }
    }
    $psi.Arguments = $quoted -join ' '
    $p = [Diagnostics.Process]::Start($psi)
    if ($null -ne $InputText) { $p.StandardInput.Write($InputText); $p.StandardInput.Close() }
    $stdout = $p.StandardOutput.ReadToEndAsync()
    $stderr = $p.StandardError.ReadToEndAsync()
    if (!$p.WaitForExit(20000)) { $p.Kill(); throw "workbench timeout: $($psi.Arguments)" }
    $out = $stdout.Result
    $err = $stderr.Result
    if ($p.ExitCode -ne 0) { throw "command failed ($($Arguments -join ' ')): $($p.ExitCode) $err" }
    return $out
}
$help = Invoke-Text @('--help')
if ($help -notmatch 'context' -or $help -notmatch 'serve \[--mcp\]') { throw 'missing shared CLI help' }
if ((Invoke-Text @('help')) -cne $help) { throw 'help alias mismatch' }
$expectedVersion = (Get-Content -Raw .\version.txt).Trim().ToLowerInvariant()
$version = (Invoke-Text @('--version')).Trim()
if ($version -cne $expectedVersion) { throw "Unexpected version '$version', wanted '$expectedVersion'" }
foreach ($text in @($help, (Invoke-Text @('memory','--help')), (Invoke-Text @('help','memory')))) {
    foreach ($needle in 'memory interval', 'memory diff', 'memory snapshot', '250ms', '5s', '1.5m', '1h') {
        if (!$text.Contains($needle)) { throw "Missing $needle in requested help" }
    }
}
"PASS: $version and requested Windows help"
$info = Invoke-Text @('info', $exe, 'summary')
$j = $info | ConvertFrom-Json
if ($j.format -ne 'PE32+' -or $j.arch -ne 'x86_64' -or $j.bytes -le 0) { throw "bad summary: $info" }
Copy-Item -Force $exe 'quoted input.exe'
$quoted = Invoke-Text @('info', 'quoted input.exe', 'sections') | ConvertFrom-Json
if ($quoted.sections.Count -lt 1) { throw 'quoted path parsing failed' }
$disas = Invoke-Text @('disas', $exe, $j.entry, '4') | ConvertFrom-Json
if ($disas.instructions.Count -lt 1) { throw 'disassembly failed' }
$functions = Invoke-Text @('info', $exe, 'functions') | ConvertFrom-Json
if (!$functions.functions.Count) { throw 'missing function index' }
$ctx = Invoke-Text @('context', $exe, $functions.functions[0].va, '--limit', '4') | ConvertFrom-Json
if ($ctx.schema -ne 'defogger.function-context') { throw 'context failed' }
$rpc = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' + "`r`n" +
       '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' + "`r`n"
$mcp = Invoke-Text @('serve', '--mcp') $rpc
if ($mcp -notmatch 'protocolVersion' -or $mcp -notmatch 'defogger_open') { throw "MCP failed: $mcp" }
$livePsi = New-Object Diagnostics.ProcessStartInfo
$livePsi.FileName = $exe
$livePsi.Arguments = 'live'
$livePsi.UseShellExecute = $false
$livePsi.RedirectStandardOutput = $true
$livePsi.RedirectStandardError = $true
$liveProc = [Diagnostics.Process]::Start($livePsi)
$liveOut = $liveProc.StandardOutput.ReadToEnd()
$liveErr = $liveProc.StandardError.ReadToEnd()
if (!$liveProc.WaitForExit(20000)) { $liveProc.Kill(); throw 'unsupported command did not exit' }
if ($liveProc.ExitCode -ne 127 -or $liveOut.Length -ne 0 -or $liveErr -notmatch 'live debugging requires Linux') {
    throw "live unexpectedly available: $($liveProc.ExitCode) $liveErr"
}
Remove-Item 'quoted input.exe'
'PASS: shared workbench info, disassembly, context, quoted paths and MCP on Windows'

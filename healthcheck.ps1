[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'engines.json'),
    [ValidateRange(100, 60000)]
    [int]$ProbeTimeoutMs = 5000,
    [switch]$PassThru
)

# Read-only, zero-token health check template.
# Never prints config contents, secrets, tokens, or API keys.
$ErrorActionPreference = 'SilentlyContinue'

if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    Write-Error "Config not found: $ConfigPath (copy engines.example.json to engines.json first)" -ErrorAction Continue
    exit 2
}

try {
    $configJson = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 -ErrorAction Stop
    $entries = ConvertFrom-Json -InputObject $configJson -ErrorAction Stop
} catch {
    Write-Error "Config is not valid UTF-8 JSON: $ConfigPath" -ErrorAction Continue
    exit 2
}

function Get-CommandVersionSafe {
    param(
        [string]$Source,
        [int]$TimeoutMs
    )
    if (-not $Source) { return 'NOT_INSTALLED' }
    $proc = $null
    $stdoutTask = $null
    $stderrTask = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $ext = [IO.Path]::GetExtension($Source).ToLowerInvariant()
        if ($ext -eq '.ps1') {
            $siblingCmd = [IO.Path]::ChangeExtension($Source, '.cmd')
            if (Test-Path -LiteralPath $siblingCmd -PathType Leaf) {
                $psi.FileName = $env:ComSpec
                $psi.Arguments = '/d /s /c ""{0}" --version"' -f $siblingCmd
            } else {
                $psi.FileName = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
                $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" --version' -f $Source
            }
        } elseif (($ext -eq '.cmd') -or ($ext -eq '.bat')) {
            $psi.FileName = $env:ComSpec
            $psi.Arguments = '/d /s /c ""{0}" --version"' -f $Source
        } else {
            $psi.FileName = $Source
            $psi.Arguments = '--version'
        }
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        if (-not $proc.Start()) { return 'START_FAILED' }
        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutMs)) {
            $taskkillPath = Join-Path $env:SystemRoot 'System32\taskkill.exe'
            if (Test-Path -LiteralPath $taskkillPath -PathType Leaf) {
                try {
                    & $taskkillPath /PID $proc.Id /T /F 2>$null | Out-Null
                } catch { }
            }
            if (-not $proc.HasExited) {
                try { $proc.Kill() } catch { }
            }
            try { $proc.WaitForExit(2000) | Out-Null } catch { }
            return 'TIMEOUT'
        }
        $output = $stdoutTask.Result + "`n" + $stderrTask.Result
        $match = [regex]::Match($output, '(?<!\d)(\d+\.\d+(?:\.\d+){0,2})(?!\d)')
        if ($match.Success) { return $match.Groups[1].Value }
        return $(if ($proc.ExitCode -eq 0) { 'UNKNOWN' } else { 'COMMAND_FAILED' })
    } catch {
        return 'CHECK_FAILED'
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Test-SyncPairs {
    param([object[]]$Pairs)
    if (-not $Pairs -or $Pairs.Count -eq 0) { return 'N/A' }
    $ok = @()
    $bad = @()
    foreach ($p in $Pairs) {
        if (-not (Test-Path -LiteralPath $p.Primary -PathType Leaf)) { $bad += "$($p.Label):primary_missing"; continue }
        if (-not (Test-Path -LiteralPath $p.Sync -PathType Leaf)) { $bad += "$($p.Label):sync_missing"; continue }
        $h1 = (Get-FileHash -LiteralPath $p.Primary -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $p.Sync -Algorithm SHA256).Hash
        if ($h1 -eq $h2) { $ok += $p.Label } else { $bad += "$($p.Label):hash_mismatch" }
    }
    if ($bad.Count -gt 0) { return "ABNORMAL ($($bad -join '; '))" }
    return "OK ($($ok -join ', '))"
}

$results = foreach ($e in $entries) {
    $cmd = Get-Command -Name $e.Command -ErrorAction SilentlyContinue | Select-Object -First 1
    $ver = Get-CommandVersionSafe -Source $(if ($cmd) { [string]$cmd.Source } else { $null }) -TimeoutMs $ProbeTimeoutMs
    $sync = Test-SyncPairs -Pairs $e.SyncPairs
    $status = if ($ver -in @('NOT_INSTALLED','START_FAILED','TIMEOUT','COMMAND_FAILED','CHECK_FAILED','UNKNOWN') -or $sync -like 'ABNORMAL*') { 'ABNORMAL' } else { 'OK' }
    [PSCustomObject]@{
        Engine     = $e.Name
        Version    = $ver
        ConfigSync = $sync
        Status     = $status
    }
}

if ($PassThru) {
    return $results
}
$results | Format-Table -AutoSize

[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'engines.json'),
    [switch]$PassThru
)

# Read-only, zero-token health check template.
# Never prints config contents, secrets, tokens, or API keys.
$ErrorActionPreference = 'SilentlyContinue'

if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    Write-Error "Config not found: $ConfigPath (copy engines.example.json to engines.json first)"
    exit 2
}

$entries = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json

function Get-CommandVersionSafe {
    param([string]$Source)
    if (-not $Source) { return 'NOT_INSTALLED' }
    $proc = $null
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
        if (-not $proc.WaitForExit(5000)) {
            try { $proc.Kill() } catch { }
            return 'TIMEOUT'
        }
        $output = ($proc.StandardOutput.ReadToEnd()) + "`n" + ($proc.StandardError.ReadToEnd())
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
    $ver = Get-CommandVersionSafe -Source $(if ($cmd) { [string]$cmd.Source } else { $null })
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

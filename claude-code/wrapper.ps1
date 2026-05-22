# ============================================================================
# AI Night Shift — Wrapper Script (Windows PowerShell)
# ============================================================================

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path $MyInvocation.MyCommand.Path
$env:NIGHT_SHIFT_DIR = if ($env:NIGHT_SHIFT_DIR) { $env:NIGHT_SHIFT_DIR } else { (Resolve-Path (Join-Path $ScriptDir "..")).Path }

# Detect active PowerShell executable to avoid "pwsh.exe" not found on Windows PowerShell
$PSExe = (Get-Process -Id $PID).Path


# Load config if available
$configFile = Join-Path $env:NIGHT_SHIFT_DIR "config.ps1"
if (Test-Path $configFile) {
    . $configFile
}

$logsDir = Join-Path $env:NIGHT_SHIFT_DIR "logs"
if (-not (Test-Path $logsDir)) {
    New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
}

$dateTag = Get-Date -Format "yyyy-MM-dd"
$wrapperLog = Join-Path $logsDir "wrapper_$dateTag.log"

function Log-Wrapper ($Msg) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $formatted = "[$timestamp] [wrapper] $Msg"
    Write-Host $formatted
    Add-Content -Path $wrapperLog -Value $formatted -Encoding utf8
}

Log-Wrapper "=== Night Shift Wrapper Starting ==="

# ── Phase 1: Pre-shift plugins ──
Log-Wrapper "Running pre-shift plugins..."
try {
    $loaderPath = Join-Path $env:NIGHT_SHIFT_DIR "plugins/plugin_loader.ps1"
    if (Test-Path $loaderPath) {
        & $PSExe -NoProfile -File $loaderPath --phase pre | Out-String | ForEach-Object {
            Log-Wrapper $_
        }
    } else {
        Log-Wrapper "Plugin loader not found at $loaderPath"
    }
}
catch {
    Log-Wrapper "Error running pre-shift plugins: $_"
}

# ── Phase 2: Main night shift ──
Log-Wrapper "Starting night shift..."
$shiftExit = 0
try {
    $runnerPath = Join-Path $env:NIGHT_SHIFT_DIR "claude-code/night_shift.ps1"
    # Forward all arguments using scriptblock execution or direct calling
    # In PowerShell, $args captures all undeclared parameters
    & $PSExe -NoProfile -File $runnerPath $args | Out-String | ForEach-Object {
        Log-Wrapper $_
    }
}
catch {
    Log-Wrapper "Night shift execution failed with error: $_"
    $shiftExit = 1
}

Log-Wrapper "Night shift completed with exit code $shiftExit"

# ── Phase 3: Post-shift plugins ──
Log-Wrapper "Running post-shift plugins..."
try {
    $loaderPath = Join-Path $env:NIGHT_SHIFT_DIR "plugins/plugin_loader.ps1"
    if (Test-Path $loaderPath) {
        & $PSExe -NoProfile -File $loaderPath --phase post | Out-String | ForEach-Object {
            Log-Wrapper $_
        }
    }
}
catch {
    Log-Wrapper "Error running post-shift plugins: $_"
}

# ── Phase 4: Summary ──
$summaryFile = Join-Path $env:NIGHT_SHIFT_DIR "reports/$($dateTag)_summary.md"
if (Test-Path $summaryFile) {
    Log-Wrapper "Summary available at: $summaryFile"
}

Log-Wrapper "=== Night Shift Wrapper Complete ==="

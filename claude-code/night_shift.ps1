# ============================================================================
# AI Night Shift — Main Runner (Windows PowerShell)
# ============================================================================

param(
    [int]$MaxRounds,
    [int]$WindowHours,
    [string]$Prompt,
    [int]$Timeout,
    [string]$Adapter
)

$ErrorActionPreference = "Stop"

# ── Load config if available ──
$ScriptDir = Split-Path $MyInvocation.MyCommand.Path
$env:NIGHT_SHIFT_DIR = if ($env:NIGHT_SHIFT_DIR) { $env:NIGHT_SHIFT_DIR } else { (Resolve-Path (Join-Path $ScriptDir "..")).Path }

$configFile = Join-Path $env:NIGHT_SHIFT_DIR "config.ps1"
if (Test-Path $configFile) {
    . $configFile
}

# ── Fallback Configurations (override via parameters or environment variables) ──
$env:MAX_ROUNDS = if ($MaxRounds) { $MaxRounds.ToString() } elseif ($env:MAX_ROUNDS) { $env:MAX_ROUNDS } else { "5" }
$env:WINDOW_HOURS = if ($WindowHours) { $WindowHours.ToString() } elseif ($env:WINDOW_HOURS) { $env:WINDOW_HOURS } else { "6" }
$env:ROUND_TIMEOUT = if ($Timeout) { $Timeout.ToString() } elseif ($env:ROUND_TIMEOUT) { $env:ROUND_TIMEOUT } else { "9000" }
$env:AGENT_ADAPTER = if ($Adapter) { $Adapter } elseif ($env:AGENT_ADAPTER) { $env:AGENT_ADAPTER } else { "claude-code" }

$logsDir = Join-Path $env:NIGHT_SHIFT_DIR "logs"
$reportsDir = Join-Path $env:NIGHT_SHIFT_DIR "reports"
$promptFile = if ($Prompt) { $Prompt } else { Join-Path $env:NIGHT_SHIFT_DIR "claude-code/prompt_template.txt" }
$nightChat = Join-Path $env:NIGHT_SHIFT_DIR "protocols/night_chat.md"
$sharedNotes = Join-Path $env:NIGHT_SHIFT_DIR "protocols/examples/shared_task_notes.md"

$rateLimitWait = if ($env:RATE_LIMIT_WAIT) { [int]$env:RATE_LIMIT_WAIT } else { 3600 }
$shutdownBuffer = if ($env:SHUTDOWN_BUFFER) { [int]$env:SHUTDOWN_BUFFER } else { 300 }
$completionSignal = if ($env:COMPLETION_SIGNAL) { $env:COMPLETION_SIGNAL } else { "NIGHT_SHIFT_COMPLETE" }
$completionThreshold = if ($env:COMPLETION_THRESHOLD) { [int]$env:COMPLETION_THRESHOLD } else { 2 }

# Ensure directories exist
if (-not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
if (-not (Test-Path $reportsDir)) { New-Item -ItemType Directory -Path $reportsDir -Force | Out-Null }

$dateTag = Get-Date -Format "yyyy-MM-dd"
$sessionLog = Join-Path $logsDir "session_$dateTag.log"

function Log-Message ($Msg) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $formatted = "[$timestamp] $Msg"
    Write-Host $formatted
    Add-Content -Path $sessionLog -Value $formatted -Encoding utf8
}

# ── PID Lock to prevent concurrent runs ──
$lockDir = Join-Path $logsDir "night_shift.lock"
if (Test-Path $lockDir) {
    $oldPidStr = Get-Content (Join-Path $lockDir "pid") -ErrorAction SilentlyContinue
    if ($oldPidStr) {
        $oldPid = [int]$oldPidStr
        $proc = Get-Process -Id $oldPid -ErrorAction SilentlyContinue
        if ($null -ne $proc) {
            Log-Message "ERROR: Night shift already running (PID $oldPid)"
            exit 1
        }
    }
    # Stale lock cleanup
    Log-Message "WARN: Stale lock found, cleaning up"
    Remove-Item -Path $lockDir -Recurse -Force -ErrorAction SilentlyContinue
}

New-Item -ItemType Directory -Path $lockDir -Force | Out-Null
$PID | Out-File -FilePath (Join-Path $lockDir "pid") -Encoding utf8

# Setup clean termination
$exiting = $false
function Cleanup-Lock {
    if (-not $exiting) {
        $global:exiting = $true
        Remove-Item -Path $lockDir -Recurse -Force -ErrorAction SilentlyContinue
        Log-Message "Night shift session ended"
    }
}

# ── Load Agent Adapter ──
$adapterFile = Join-Path $env:NIGHT_SHIFT_DIR "adapters/$($env:AGENT_ADAPTER).ps1"
if (-not (Test-Path $adapterFile)) {
    Log-Message "ERROR: Adapter not found: $adapterFile"
    Cleanup-Lock
    exit 1
}

# Source the adapter
. $adapterFile

if (-not (Verify-Adapter)) {
    Log-Message "ERROR: $(Get-AdapterName) CLI not found. Install it first."
    Cleanup-Lock
    exit 1
}

# ── Main Loop ──
Log-Message "=== Night Shift Started ==="
Log-Message "Config: max_rounds=$($env:MAX_ROUNDS), window=$($env:WINDOW_HOURS)h, timeout=$($env:ROUND_TIMEOUT)s"
Log-Message "Agent: $(Get-AdapterName) (adapter: $($env:AGENT_ADAPTER))"
Log-Message "Prompt: $promptFile"

$startTime = Get-Date
$windowEnd = $startTime.AddHours([double]$env:WINDOW_HOURS)
Log-Message "Window ends at: $($windowEnd.ToString('yyyy-MM-dd HH:mm:ss'))"

$round = 0
$consecutiveComplete = 0
$maxRoundsInt = [int]$env:MAX_ROUNDS

if (-not (Test-Path $promptFile)) {
    Log-Message "ERROR: Prompt file not found: $promptFile"
    Cleanup-Lock
    exit 1
}
$promptTemplate = Get-Content -Path $promptFile -Raw

while ($round -lt $maxRoundsInt) {
    $round++
    $now = Get-Date
    $remainingSec = [int]($windowEnd - $now).TotalSeconds

    if ($remainingSec -le $shutdownBuffer) {
        Log-Message "Window expiring in $($remainingSec)s (buffer=$shutdownBuffer s), stopping"
        break
    }

    $effectiveTimeout = [int]$env:ROUND_TIMEOUT
    if (($remainingSec - $shutdownBuffer) -lt $effectiveTimeout) {
        $effectiveTimeout = $remainingSec - $shutdownBuffer
    }

    Log-Message "--- Round $round/$maxRoundsInt (timeout: ${effectiveTimeout}s) ---"

    # Write round start to night_chat
    if (Test-Path $nightChat) {
        $chatTime = Get-Date -Format "HH:mm"
        "[$chatTime] NightShift: Round $round started" | Add-Content -Path $nightChat -Encoding utf8
    }

    # Inject shared notes context (cross-round memory)
    $notesContext = ""
    if (Test-Path $sharedNotes) {
        $notesContext = Get-Content -Path $sharedNotes -Raw
    }

    # Build prompt
    $roundPrompt = $promptTemplate
    $roundPrompt = $roundPrompt.Replace("{ROUND}", $round.ToString())
    $roundPrompt = $roundPrompt.Replace("{MAX_ROUNDS}", $maxRoundsInt.ToString())
    $roundPrompt = $roundPrompt.Replace("{DATE}", $dateTag)
    $roundPrompt = $roundPrompt.Replace("{REMAINING_TIME}", "$([int]($remainingSec / 60)) minutes")
    $roundPrompt = $roundPrompt.Replace("{SHARED_NOTES}", $notesContext)

    # Execute
    $roundReport = Join-Path $reportsDir "$($dateTag)_round${round}.md"
    
    $roundExit = 0
    try {
        $roundExit = Run-Adapter -Prompt $roundPrompt -OutputFile $roundReport -TimeoutSec $effectiveTimeout
    }
    catch {
        Log-Message "Exception running adapter: $_"
        $roundExit = 1
    }

    # Handle results
    switch ($roundExit) {
        0 {
            Log-Message "Round $round completed successfully"
        }
        124 {
            Log-Message "Round $round timed out (${effectiveTimeout}s)"
        }
        default {
            if (Check-AdapterRateLimit -OutputFile $roundReport) {
                Log-Message "Rate limit detected, waiting $($rateLimitWait)s..."
                if (Test-Path $nightChat) {
                    $chatTime = Get-Date -Format "HH:mm"
                    "[$chatTime] NightShift: Rate limited, waiting $([int]($rateLimitWait / 60))min" | Add-Content -Path $nightChat -Encoding utf8
                }
                Start-Sleep -Seconds $rateLimitWait
                $round-- # Retry this round
                continue
            }
            Log-Message "Round $round failed with exit code $roundExit"
        }
    }

    # Check for completion signal
    if (Check-AdapterCompletion -OutputFile $roundReport -Signal $completionSignal) {
        $consecutiveComplete++
        Log-Message "Completion signal detected ($consecutiveComplete/$completionThreshold)"
        if ($consecutiveComplete -ge $completionThreshold) {
            Log-Message "Completion threshold reached, stopping early"
            break
        }
    } else {
        $consecutiveComplete = 0
    }

    # Write summary to night_chat
    if (Test-Path $nightChat) {
        $chatTime = Get-Date -Format "HH:mm"
        $summary = ""
        if (Test-Path $roundReport) {
            $lines = Get-Content -Path $roundReport
            if ($lines.Count -gt 5) {
                $lastFew = $lines[-5..-1]
                $summary = ($lastFew | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -First 3) -join " "
            }
        }
        "[$chatTime] NightShift: Round $round done — $(if ($summary) { $summary } else { "no output" })" | Add-Content -Path $nightChat -Encoding utf8
    }

    Start-Sleep -Seconds 5
}

# ── Generate Summary ──
$summaryFile = Join-Path $reportsDir "$($dateTag)_summary.md"
$sessionStart = ""
if (Test-Path $sessionLog) {
    $firstLine = Get-Content -Path $sessionLog -First 1
    if ($firstLine -match '\[(.*?)\]') {
        $sessionStart = $Matches[1]
    }
}

$summaryContent = "# Night Shift Report — $dateTag`r`n`r`n" +
                  "- Rounds completed: $round / $maxRoundsInt`r`n" +
                  "- Window: $($env:WINDOW_HOURS)h`r`n" +
                  "- Started: $sessionStart`r`n" +
                  "- Ended: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`r`n`r`n" +
                  "## Round Reports`r`n"

$summaryContent | Set-Content -Path $summaryFile -Encoding utf8

$reports = Get-ChildItem -Path $reportsDir -Filter "$($dateTag)_round*.md" | Sort-Object Name
foreach ($f in $reports) {
    $base = $f.BaseName
    $headLines = Get-Content -Path $f.FullName -First 20
    $joinedHead = $headLines -join "`r`n"
    
    $roundSection = "`r`n### $base`r`n" +
                    "``````r`n" +
                    $joinedHead + "`r`n" +
                    "``````r`n"
    Add-Content -Path $summaryFile -Value $roundSection -Encoding utf8
}

Log-Message "Summary written to $summaryFile"
Log-Message "=== Night Shift Complete ($round rounds) ==="

Cleanup-Lock

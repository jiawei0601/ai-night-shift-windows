# ============================================================================
# AI Night Shift — Gemini Patrol (Windows PowerShell)
# ============================================================================

param(
    [string]$Prompt,
    [string]$Output
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path $MyInvocation.MyCommand.Path
$env:NIGHT_SHIFT_DIR = if ($env:NIGHT_SHIFT_DIR) { $env:NIGHT_SHIFT_DIR } else { (Resolve-Path (Join-Path $ScriptDir "..")).Path }

# Load config if available
$configFile = Join-Path $env:NIGHT_SHIFT_DIR "config.ps1"
if (Test-Path $configFile) {
    . $configFile
}

$logsDir = Join-Path $env:NIGHT_SHIFT_DIR "logs"
$inboxDir = Join-Path $env:NIGHT_SHIFT_DIR "protocols/bot_inbox/gemini"
$promptFile = if ($Prompt) { $Prompt } else { Join-Path $env:NIGHT_SHIFT_DIR "gemini/prompt_template.txt" }
$nightChat = Join-Path $env:NIGHT_SHIFT_DIR "protocols/night_chat.md"
$outputFile = if ($Output) { $Output } else { Join-Path $env:NIGHT_SHIFT_DIR "logs/patrol_output.txt" }

$geminiBin = if ($env:GEMINI_BIN) { $env:GEMINI_BIN } else { "gemini" }

if (-not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
if (-not (Test-Path $inboxDir)) { New-Item -ItemType Directory -Path $inboxDir -Force | Out-Null }

$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm"
$dateTag = Get-Date -Format "yyyy-MM-dd"
$patrolLog = Join-Path $logsDir "patrol_$dateTag.log"

function Log-Patrol ($Msg) {
    $time = Get-Date -Format "HH:mm:ss"
    $formatted = "[$time] $Msg"
    Write-Host $formatted
    Add-Content -Path $patrolLog -Value $formatted -Encoding utf8
}

# ── Collect inbox items (Pure PowerShell native JSON, no python required!) ──
$items = @()
$files = @()
if (Test-Path $inboxDir) {
    $files = Get-ChildItem -Path $inboxDir -Filter "*.json" | Where-Object { $_.FullName -notmatch 'done' }
    foreach ($f in $files) {
        try {
            $content = Get-Content -Path $f.FullName -Raw | ConvertFrom-Json
            $t = $content.type
            if ($t -eq "linear_task") {
                $items += "Task [$($content.task_id)] $($content.title) (state: $($content.state))"
            } elseif ($t -eq "linear_comment") {
                $items += "Comment [$($content.task_id)] by $($content.by_whom)"
            } elseif ($t -eq "message") {
                $items += "Message from $($content.from)"
            }
        }
        catch {
            # Silently skip corrupted JSON files
        }
    }
}
$inboxContent = if ($items.Count -gt 0) { $items -join "`n" } else { "No pending items" }

# ── Collect recent night_chat messages ──
$recentChat = ""
if (Test-Path $nightChat) {
    $chatLines = Get-Content -Path $nightChat
    if ($chatLines.Count -gt 10) {
        $recentChat = ($chatLines[-10..-1]) -join "`n"
    } else {
        $recentChat = $chatLines -join "`n"
    }
}

# ── Build prompt ──
if (-not (Test-Path $promptFile)) {
    Log-Patrol "ERROR: Prompt file not found: $promptFile"
    exit 1
}

$promptTemplate = Get-Content -Path $promptFile -Raw
$promptText = $promptTemplate
$promptText = $promptText.Replace("{TIMESTAMP}", $timestamp)
$promptText = $promptText.Replace("{INBOX}", $inboxContent)
$promptText = $promptText.Replace("{RECENT_CHAT}", $recentChat)

# ── Execute Gemini CLI ──
Log-Patrol "Patrol started"

# Check if gemini CLI exists
if (-not (Get-Command $geminiBin -ErrorAction SilentlyContinue)) {
    Log-Patrol "ERROR: Gemini CLI binary '$geminiBin' not found."
    exit 1
}

$geminiExit = 0
$result = ""
try {
    # Execute gemini CLI
    $outputLines = & $geminiBin -p $promptText --approval-mode yolo 2>&1
    
    # Filter output lines (removing cached logs, errors)
    $filtered = $outputLines | Where-Object { 
        $_ -notmatch "^Loaded cached" -and 
        $_ -notmatch "^\[ERROR\]" -and 
        [string]::ReferenceEquals($_, [string]::Empty) -eq $false
    }
    
    $result = ($filtered | Select-Object -First 30) -join "`n"
}
catch {
    $geminiExit = 1
}

if ($geminiExit -ne 0 -and [string]::IsNullOrEmpty($result)) {
    Log-Patrol "ERROR: Gemini CLI failed. Inbox items NOT marked as done."
} elseif (-not [string]::IsNullOrEmpty($result)) {
    # Write output
    $result | Set-Content -Path $outputFile -Encoding utf8

    # Append to night_chat
    if (Test-Path $nightChat) {
        $chatTime = Get-Date -Format "HH:mm"
        $headline = ($result -split "`n" | Select-Object -First 3) -join " "
        $cleanedHeadline = $headline.Replace("`r", "").Replace("`n", " ")
        "[$chatTime] GeminiPatrol: $cleanedHeadline" | Add-Content -Path $nightChat -Encoding utf8
    }

    # Move processed inbox items to done (only if Gemini succeeded)
    if ($files.Count -gt 0) {
        $doneDir = Join-Path $inboxDir "done"
        if (-not (Test-Path $doneDir)) {
            New-Item -ItemType Directory -Path $doneDir -Force | Out-Null
        }
        foreach ($f in $files) {
            Move-Item -Path $f.FullName -Destination (Join-Path $doneDir $f.Name) -Force -ErrorAction SilentlyContinue
        }
    }

    $lineCount = ($result -split "`n").Count
    Log-Patrol "Patrol complete: $lineCount lines output"
} else {
    Log-Patrol "Patrol complete: no actionable items"
}

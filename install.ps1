# ============================================================================
# AI Night Shift - One-Click Installer (Windows PowerShell)
# ============================================================================

$ErrorActionPreference = "Stop"

# -- Defaults --
$InstallDir = $PSScriptRoot
$SetupTasks = $true
$ClaudeSchedule = "17:00"      # 5 PM Local
$GeminiSchedule = "17:45"      # 5:45 PM Local

function Show-Header {
    Write-Host "" -ForegroundColor Cyan
    Write-Host "  +---------------------------------------+" -ForegroundColor Cyan
    Write-Host "  |       AI Night Shift Installer        |" -ForegroundColor Cyan
    Write-Host "  |   Multi-Agent Autonomous Framework    |" -ForegroundColor Cyan
    Write-Host "  |          (Windows PowerShell)         |" -ForegroundColor Cyan
    Write-Host "  +---------------------------------------+" -ForegroundColor Cyan
    Write-Host "" -ForegroundColor Cyan
}

function Log-Info {
    param([string]$Msg)
    $prefix = "[" + "INFO" + "] "
    Write-Host ($prefix + $Msg) -ForegroundColor Green
}

function Log-Warn {
    param([string]$Msg)
    $prefix = "[" + "WARN" + "] "
    Write-Host ($prefix + $Msg) -ForegroundColor Yellow
}

function Log-Error {
    param([string]$Msg)
    $prefix = "[" + "ERROR" + "] "
    Write-Host ($prefix + $Msg) -ForegroundColor Red
}

Show-Header

# -- Pre-flight checks --
Log-Info "Checking prerequisites..."

# Check for AI CLI tools
$hasClaude = $null -ne (Get-Command claude -ErrorAction SilentlyContinue)
$hasGemini = $null -ne (Get-Command gemini -ErrorAction SilentlyContinue)

if (-not $hasClaude -and -not $hasGemini) {
    Log-Warn "Neither 'claude' nor 'gemini' CLI was found."
    Log-Warn "Install at least one to use the night shift system:"
    Log-Warn "  Claude Code: npm install -g @anthropic-ai/claude-code"
    Log-Warn "  Gemini CLI:  npm install -g @google/gemini-cli"
    Log-Warn "Continuing installation..."
}

# -- Create directory structure --
Log-Info "Creating directory structure at $InstallDir..."

$dirs = @(
    "claude-code",
    "gemini",
    "openclaw",
    "protocols/bot_inbox/claude/done",
    "protocols/bot_inbox/gemini/done",
    "protocols/bot_inbox/heartbeat/done",
    "protocols/examples",
    "templates",
    "dashboard",
    "plugins/examples",
    "docs",
    "logs",
    "reports",
    "research"
)

foreach ($d in $dirs) {
    $targetPath = Join-Path $InstallDir $d
    if (-not (Test-Path $targetPath)) {
        New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
    }
}

# -- Initialize night_chat.md --
$nightChatFile = Join-Path $InstallDir "protocols/night_chat.md"
if (-not (Test-Path $nightChatFile)) {
    $timestamp = Get-Date -Format "HH:mm"
    $chatContent = "# Night Chat - Agent Communication Log`r`n`r`n" +
                   "[" + $timestamp + "] System: Night shift framework initialized`r`n"
    Set-Content -Path $nightChatFile -Value $chatContent -Encoding utf8
    Log-Info "Initialized night_chat.md"
}

# -- Create config.ps1 if it does not exist --
$configFile = Join-Path $InstallDir "config.ps1"
if (-not (Test-Path $configFile)) {
    $configContent = "# ============================================================================`r`n" +
                     "# AI Night Shift - Windows PowerShell Configuration`r`n" +
                     "# ============================================================================`r`n`r`n" +
                     "# -- General --`r`n" +
                     "`$env:NIGHT_SHIFT_DIR = `"$InstallDir`"`r`n" +
                     "`$env:AGENT_NAME = `"my-agent`"`r`n`r`n" +
                     "# -- Agent Adapter --`r`n" +
                     "`$env:AGENT_ADAPTER = `"claude-code`"`r`n`r`n" +
                     "# -- Night Shift Settings --`r`n" +
                     "`$env:MAX_ROUNDS = `"5`"`r`n" +
                     "`$env:WINDOW_HOURS = `"6`"`r`n" +
                     "`$env:ROUND_TIMEOUT = `"9000`"`r`n" +
                     "`$env:RATE_LIMIT_WAIT = `"3600`"`r`n" +
                     "`$env:SHUTDOWN_BUFFER = `"300`"`r`n" +
                     "`$env:SKIP_PERMISSIONS = `"false`"`r`n`r`n" +
                     "# -- Gemini Module --`r`n" +
                     "`$env:GEMINI_BIN = `"gemini`"`r`n"
    Set-Content -Path $configFile -Value $configContent -Encoding utf8
    Log-Info "Created config.ps1"
}

# -- Setup Windows Task Scheduler --
if ($SetupTasks) {
    Log-Info "Registering Windows Task Scheduler tasks..."
    
    $wrapperPath = Join-Path $InstallDir "claude-code/wrapper.ps1"
    $patrolPath = Join-Path $InstallDir "gemini/patrol.ps1"
    
    # Check if running as administrator
    $currentUser = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = $currentUser.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    
    if (-not $isAdmin) {
        Log-Warn "Not running as Administrator. Cannot register tasks directly in Task Scheduler."
        Log-Warn "To schedule automatic runs, please run the following commands in an Administrator PowerShell window:"
        Write-Host ""
        if ($hasClaude) {
            Write-Host "Register-ScheduledTask -TaskName 'AI-Night-Shift-Claude' -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -File \"$wrapperPath\"') -Trigger (New-ScheduledTaskTrigger -Daily -At $ClaudeSchedule) -Description 'AI Night Shift - Claude Code Autonomous Development' -Force" -ForegroundColor Cyan
        }
        if ($hasGemini) {
            Write-Host "Register-ScheduledTask -TaskName 'AI-Night-Shift-Gemini-Patrol' -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -File \"$patrolPath\"') -Trigger (New-ScheduledTaskTrigger -Daily -At $GeminiSchedule) -Description 'AI Night Shift - Gemini Periodic Patrol' -Force" -ForegroundColor Cyan
        }
        Write-Host ""
    } else {
        try {
            if ($hasClaude) {
                $actionClaude = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -File `"$wrapperPath`""
                $triggerClaude = New-ScheduledTaskTrigger -Daily -At $ClaudeSchedule
                Register-ScheduledTask -TaskName "AI-Night-Shift-Claude" -Action $actionClaude -Trigger $triggerClaude -Description "AI Night Shift - Claude Code Autonomous Development" -Force | Out-Null
                Log-Info "Registered Task: AI-Night-Shift-Claude (Daily at $ClaudeSchedule)"
            }
            if ($hasGemini) {
                $actionGemini = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -File `"$patrolPath`""
                $triggerGemini = New-ScheduledTaskTrigger -Daily -At $GeminiSchedule
                Register-ScheduledTask -TaskName "AI-Night-Shift-Gemini-Patrol" -Action $actionGemini -Trigger $triggerGemini -Description "AI Night Shift - Gemini Periodic Patrol" -Force | Out-Null
                Log-Info "Registered Task: AI-Night-Shift-Gemini-Patrol (Daily at $GeminiSchedule)"
            }
        }
        catch {
            Log-Error "Failed to register scheduled tasks: $_"
        }
    }
}

# -- Summary --
Write-Host ""
Write-Host "+-----------------------------------------------+" -ForegroundColor Green
Write-Host "|         Installation Complete!                |" -ForegroundColor Green
Write-Host "+-----------------------------------------------+" -ForegroundColor Green
Write-Host ""
Write-Host "  Install directory: $InstallDir"
Write-Host ""
Write-Host "  Modules installed:"
if ($hasClaude) { Write-Host "    [x] Claude Code night shift" -ForegroundColor Green }
if ($hasGemini) { Write-Host "    [x] Gemini patrol" -ForegroundColor Green }
Write-Host "    [x] Cross-agent protocols" -ForegroundColor Green
Write-Host "    [x] Plugin system" -ForegroundColor Green
Write-Host ""
Write-Host "  Next steps:"
Write-Host "    1. Edit config.ps1 with your settings."
Write-Host "    2. Customize prompt templates in claude-code/ and gemini/"
Write-Host "    3. Test with: cd $InstallDir; powershell -File ./claude-code/night_shift.ps1 --max-rounds 1"
Write-Host ""
Log-Info "Happy autonomous coding! "

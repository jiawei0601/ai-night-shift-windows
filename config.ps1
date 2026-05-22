# ============================================================================
# AI Night Shift — Windows PowerShell Configuration
# ============================================================================

# ── General ──
if (-not $env:NIGHT_SHIFT_DIR) {
    $env:NIGHT_SHIFT_DIR = "c:\Users\chang\OneDrive\Documents\AG\ai-night-shift"
}
$env:AGENT_NAME = "my-agent"

# ── Agent Adapter ──
# Which AI CLI to use: claude-code, codex-cli, aider, or custom
$env:AGENT_ADAPTER = "claude-code"

# Agent binary path (leave empty to use adapter default)
# $env:AGENT_BIN = "claude"

# ── Night Shift Settings ──
$env:MAX_ROUNDS = "5"
$env:WINDOW_HOURS = "6"
$env:ROUND_TIMEOUT = "9000"          # seconds per round (2.5h)
$env:RATE_LIMIT_WAIT = "3600"        # seconds to wait on rate limit
$env:SHUTDOWN_BUFFER = "300"          # seconds buffer before window end

# ⚠️ WARNING: Set to "true" ONLY if you fully understand the risks.
# This gives Claude Code unrestricted permissions (file I/O, shell commands).
$env:SKIP_PERMISSIONS = "false"

# ── Gemini Module ──
$env:GEMINI_BIN = "gemini"

# ── Reporting (Optional) ──
# $env:TELEGRAM_BOT_TOKEN = "your_bot_token_here"
# $env:TELEGRAM_CHAT_ID = "your_chat_id_here"

# ── Task Management (Optional) ──
# $env:TASK_TOOL = "file"

# ── Project Directories (for git-related plugins) ──
# $env:PROJECT_DIRS = "$env:USERPROFILE\projects"

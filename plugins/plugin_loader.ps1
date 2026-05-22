# ============================================================================
# AI Night Shift — Plugin Loader (Windows PowerShell)
# ============================================================================

param(
    [string]$Phase,
    [switch]$List
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path $MyInvocation.MyCommand.Path
$env:NIGHT_SHIFT_DIR = if ($env:NIGHT_SHIFT_DIR) { $env:NIGHT_SHIFT_DIR } else { (Resolve-Path (Join-Path $ScriptDir "..")).Path }

$pluginsDir = Join-Path $env:NIGHT_SHIFT_DIR "plugins"
$enabledDir = Join-Path $pluginsDir "enabled"
$examplesDir = Join-Path $pluginsDir "examples"
$logsDir = Join-Path $env:NIGHT_SHIFT_DIR "logs"

if (-not (Test-Path $enabledDir)) { New-Item -ItemType Directory -Path $enabledDir -Force | Out-Null }
if (-not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }

function Log-Plugin ($Msg) {
    $time = Get-Date -Format "HH:mm:ss"
    Write-Host "[$time] [plugin_loader] $Msg"
}

# ── Extract plugin metadata from headers ──
function Get-PluginMeta ($File, $Key) {
    if (-not (Test-Path $File)) { return $null }
    $content = Get-Content -Path $File -ErrorAction SilentlyContinue
    foreach ($line in $content) {
        if ($line -match "^# PLUGIN_${Key}:\s*(.*)") {
            return $Matches[1].Trim()
        }
    }
    return $null
}

# ── List Plugins ──
if ($List) {
    Write-Host "=== Enabled Plugins ===" -ForegroundColor Green
    $enabledFiles = Get-ChildItem -Path $enabledDir -Filter "*.ps1" -ErrorAction SilentlyContinue
    foreach ($f in $enabledFiles) {
        $name = Get-PluginMeta -File $f.FullName -Key "NAME"
        $pluginPhase = Get-PluginMeta -File $f.FullName -Key "PHASE"
        $dispPhase = if ($pluginPhase) { $pluginPhase } else { '?' }
        $dispName = if ($name) { $name } else { $f.BaseName }
        Write-Host "  [$dispPhase] $dispName — $($f.FullName)"
    }
    Write-Host ""
    Write-Host "=== Available Examples ===" -ForegroundColor Yellow
    $exampleFiles = Get-ChildItem -Path $examplesDir -Filter "*.ps1" -ErrorAction SilentlyContinue
    foreach ($f in $exampleFiles) {
        $name = Get-PluginMeta -File $f.FullName -Key "NAME"
        $pluginPhase = Get-PluginMeta -File $f.FullName -Key "PHASE"
        $dispPhase = if ($pluginPhase) { $pluginPhase } else { '?' }
        $dispName = if ($name) { $name } else { $f.BaseName }
        Write-Host "  [$dispPhase] $dispName — $($f.Name)"
    }
    Write-Host ""
    Write-Host "Enable a plugin: Copy-Item $($examplesDir)\plugin.ps1 $($enabledDir)\" -ForegroundColor Cyan
    exit 0
}

# ── Run Plugins ──
$pluginCount = 0
$pluginErrors = 0
$dateStr = Get-Date -Format "yyyyMMdd"

$enabledPlugins = Get-ChildItem -Path $enabledDir -Filter "*.ps1" -ErrorAction SilentlyContinue

foreach ($pluginFile in $enabledPlugins) {
    $name = Get-PluginMeta -File $pluginFile.FullName -Key "NAME"
    $pluginPhase = Get-PluginMeta -File $pluginFile.FullName -Key "PHASE"
    
    $name = if ($name) { $name } else { $pluginFile.BaseName }
    $pluginPhase = if ($pluginPhase) { $pluginPhase } else { "task" }

    # Filter by phase if specified
    if (-not [string]::IsNullOrEmpty($Phase) -and $pluginPhase -ne $Phase) {
        continue
    }

    $pluginCount++
    $pluginLog = Join-Path $logsDir "plugin_${name}_$dateStr.log"

    Log-Plugin "Running plugin: $name (phase: $pluginPhase)"

    # Execute plugin with job timeout (5 min max / 300 seconds)
    $job = Start-Job -ScriptBlock {
        param($path)
        . $path
    } -ArgumentList $pluginFile.FullName

    $completed = Wait-Job $job -Timeout 300
    
    if ($null -eq $completed) {
        # Timeout
        Stop-Job $job
        Remove-Job $job
        $pluginErrors++
        $errMsg = "[$(Get-Date -Format 'HH:mm:ss')] Plugin ${name}: TIMEOUT (300s)"
        Log-Plugin "Plugin ${name}: TIMEOUT (300s)"
        Add-Content -Path $pluginLog -Value $errMsg -Encoding utf8
    } else {
        $output = Receive-Job $job -ErrorAction SilentlyContinue
        $state = $job.JobStateInfo.State
        Remove-Job $job
        
        # Save output to log file
        $output | Out-File -FilePath $pluginLog -Encoding utf8 -Force
        
        if ($state -eq "Completed") {
            Log-Plugin "Plugin ${name}: OK"
        } else {
            $pluginErrors++
            Log-Plugin "Plugin ${name}: FAILED"
        }
    }
}

if ($pluginCount -eq 0) {
    Log-Plugin "No plugins enabled for phase '$(if ($Phase) { $Phase } else { 'all' })'"
} else {
    Log-Plugin "Plugins complete: $pluginCount run, $pluginErrors errors"
}

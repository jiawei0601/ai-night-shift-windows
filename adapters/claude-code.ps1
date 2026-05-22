# ============================================================================
# Adapter: Claude Code (claude)
# Maps the generic agent interface to Claude Code CLI flags in PowerShell
# ============================================================================

$global:AGENT_BIN = if ($env:AGENT_BIN) { $env:AGENT_BIN } else { "claude" }

function Get-AdapterName {
    return "Claude Code"
}

function Verify-Adapter {
    $command = Get-Command $global:AGENT_BIN -ErrorAction SilentlyContinue
    return ($null -ne $command)
}

function Get-AdapterFlags {
    $flags = @("--print", "-p")
    if ($env:SKIP_PERMISSIONS -eq "true") {
        $flags += "--dangerously-skip-permissions"
    }
    return $flags
}

function Run-Adapter {
    param(
        [string]$Prompt,
        [string]$OutputFile,
        [int]$TimeoutSec = 9000
    )

    $flags = Get-AdapterFlags
    # Append the prompt as the last argument
    $argList = $flags + $Prompt

    $absOutputFile = [System.IO.Path]::GetFullPath($OutputFile)
    $outputDir = Split-Path $absOutputFile
    if (-not (Test-Path $outputDir)) {
        New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
    }

    # Ensure clean output file
    New-Item -ItemType File -Path $absOutputFile -Force | Out-Null

    Write-Host "Running $global:AGENT_BIN with args: $($argList -join ' ')"

    # Run the command using a background Job to handle timeouts and script wrappers (*.ps1, *.cmd) natively
    # Use $cmdArgs instead of $args to prevent conflict with PowerShell's automatic $args variable
    $job = Start-Job -ScriptBlock {
        param($bin, $cmdArgs, $outFile)
        $ErrorActionPreference = "Continue"
        & $bin $cmdArgs > $outFile 2>&1
    } -ArgumentList $global:AGENT_BIN, $argList, $absOutputFile

    # Wait for job completion with timeout
    $completed = Wait-Job $job -Timeout $TimeoutSec

    if ($null -eq $completed) {
        Write-Host "Process timed out after $TimeoutSec seconds. Terminating Job..."
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -ErrorAction SilentlyContinue
        return 124 # Linux-style timeout code
    } else {
        # Retrieve any job outputs/errors
        Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
        $state = $job.JobStateInfo.State
        Remove-Job $job -ErrorAction SilentlyContinue
        
        if ($state -eq "Completed") {
            return 0
        } else {
            return 1
        }
    }
}

function Check-AdapterRateLimit {
    param([string]$OutputFile)
    if (-not (Test-Path $OutputFile)) { return $false }
    $content = Get-Content $OutputFile -Raw
    $match = $content -match "rate.limit|too many|429|quota"
    return $match
}

function Check-AdapterCompletion {
    param(
        [string]$OutputFile,
        [string]$Signal = "NIGHT_SHIFT_COMPLETE"
    )
    if (-not (Test-Path $OutputFile)) { return $false }
    $content = Get-Content $OutputFile -Raw
    $match = $content -match $Signal
    return $match
}

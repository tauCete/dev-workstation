[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$DistroName = "Ubuntu-24.04",

    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._:-]*$')]
    [string]$OllamaModel = "qwen3:14b",

    [switch]$SkipOllama,
    [switch]$SkipModelDownload,
    [switch]$SkipOnboarding,
    [switch]$CheckOnly
)

$ErrorActionPreference = "Stop"

function Test-IsAdministratorOrMember {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $administratorSid = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $groupSids = @($identity.Groups | ForEach-Object { $_.Value })
    return $groupSids -contains $administratorSid.Value
}

function Get-WslDistributionVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Name
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $output = & $script:wsl.Source --list --verbose 2>&1
        $exitCode = $LASTEXITCODE
        $outputText = ($output | Out-String) -replace "`0", ""
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    if ($exitCode -ne 0) {
        throw "Unable to list WSL distributions (exit code $exitCode): $outputText"
    }

    $pattern = '(?im)^\s*\*?\s*' + [regex]::Escape($Name) + '\s+\S+\s+(?<Version>\d+)\s*$'
    $match = [regex]::Match($outputText, $pattern)
    if (-not $match.Success) {
        return $null
    }

    return [int]$match.Groups["Version"].Value
}

function Invoke-WslCommand {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$AllowFailure
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $output = @(& $script:wsl.Source @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
        $outputText = (($output | Out-String) -replace "`0", "").Trim()
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($outputText) {
        Write-Host $outputText
    }
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "WSL command failed with exit code ${exitCode}: $outputText"
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $outputText
    }
}

function Get-UbuntuWslInfo {
    $command = 'source /etc/os-release; printf "%s|%s|%s|%s\n" "$ID" "$VERSION_ID" "$(id -u)" "$(ps -p 1 -o comm= | tr -d "[:space:]")"'
    $result = Invoke-WslCommand -Arguments @(
        "--distribution", $script:DistroName,
        "--exec", "bash", "-lc", $command
    )

    $infoLine = @($result.Output -split "\r?\n" | Where-Object { $_ -match '^[^|]+\|[^|]+\|\d+\|[^|]+$' } | Select-Object -Last 1)
    if ($infoLine.Count -eq 0) {
        throw "Could not read the Linux distribution identity, version, user, and init system."
    }

    $fields = $infoLine[0] -split "\|", 4
    return [pscustomobject]@{
        Id        = $fields[0]
        Version   = $fields[1]
        UserId    = [int]$fields[2]
        Init      = $fields[3]
    }
}

function Test-WslCommand {
    param(
        [Parameter(Mandatory = $true)][string]$Command
    )

    $result = Invoke-WslCommand -Arguments @(
        "--distribution", $script:DistroName,
        "--exec", "bash", "-lc", $Command
    ) -AllowFailure
    return $result.ExitCode -eq 0
}

if (Test-IsAdministratorOrMember) {
    throw "Run this installer from the dedicated standard Windows account, not an Administrator account. WSL registers each distro to the Windows account that installs it."
}

$script:wsl = Get-Command wsl.exe -CommandType Application -ErrorAction SilentlyContinue
if (-not $script:wsl) {
    throw "wsl.exe was not found. Run dev-tools-install.ps1 as an administrator to prepare WSL2, restart Windows if requested, then sign in as the dedicated standard user and rerun this script."
}
$script:DistroName = $DistroName

$wslStatus = Invoke-WslCommand -Arguments @("--status") -AllowFailure
if ($wslStatus.ExitCode -ne 0) {
    throw "WSL is not ready. Complete the one-time WSL2 preparation with dev-tools-install.ps1, restart Windows if requested, and rerun this installer."
}

$distroVersion = Get-WslDistributionVersion -Name $DistroName
if ($CheckOnly) {
    if ($null -eq $distroVersion) {
        throw "WSL distribution '$DistroName' is not installed for this Windows account. Rerun without -CheckOnly to install it."
    }
    if ($distroVersion -ne 2) {
        throw "WSL distribution '$DistroName' is version $distroVersion, not WSL2."
    }
    $linuxInfo = Get-UbuntuWslInfo
    if ($linuxInfo.Id -ne "ubuntu" -or [version]$linuxInfo.Version -lt [version]"22.04") {
        throw "The selected distribution must be Ubuntu 22.04 or later; detected '$($linuxInfo.Id) $($linuxInfo.Version)'."
    }
    if ($linuxInfo.UserId -eq 0) {
        throw "The WSL default Linux user is root. Configure a non-root Linux user, then rerun this installer."
    }
    if ($linuxInfo.Init -ne "systemd") {
        throw "systemd is not PID 1 in '$DistroName'. Enable systemd for this distro and restart WSL before installing the OpenClaw Gateway service."
    }
    Write-Host "Preflight passed: $DistroName is Ubuntu $($linuxInfo.Version), WSL2, running as non-root UID $($linuxInfo.UserId), with systemd."
    exit 0
}

Write-Host ""
Write-Host "OpenClaw WSL installation plan" -ForegroundColor Cyan
Write-Host "Windows account: $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
Write-Host "WSL distribution: $DistroName"
if ($null -eq $distroVersion) {
    Write-Host "Will install Ubuntu under this Windows account; first launch may ask you to create a Linux username and password."
} elseif ($distroVersion -eq 1) {
    Write-Host "Will convert the existing distro from WSL1 to WSL2."
} else {
    Write-Host "Will reuse the existing WSL2 distro."
}
if (-not $SkipOllama) {
    Write-Host "Will install Ollama inside Ubuntu."
    if (-not $SkipModelDownload) {
        Write-Host "Will download model $OllamaModel. This is a large download."
    }
}
if (-not $SkipOnboarding) {
    Write-Host "Will run interactive OpenClaw onboarding and install the Gateway service."
} else {
    Write-Host "OpenClaw onboarding will be deferred."
}
Write-Host ""
if ((Read-Host "Continue (Y/N)?") -ine "Y") {
    Write-Host "Installation cancelled. No changes were made."
    exit 0
}

if ($null -eq $distroVersion) {
    $null = Invoke-WslCommand -Arguments @("--set-default-version", "2")
    $null = Invoke-WslCommand -Arguments @("--install", "--distribution", $DistroName)
    $distroVersion = Get-WslDistributionVersion -Name $DistroName
    if ($null -eq $distroVersion) {
        throw "Ubuntu installation did not complete. Finish the first-run Linux user setup, then rerun this script."
    }
}

if ($distroVersion -eq 1) {
    $null = Invoke-WslCommand -Arguments @("--set-version", $DistroName, "2")
    $distroVersion = Get-WslDistributionVersion -Name $DistroName
}
if ($distroVersion -ne 2) {
    throw "The selected distribution is not running as WSL2."
}

$linuxInfo = Get-UbuntuWslInfo
if ($linuxInfo.Id -ne "ubuntu" -or [version]$linuxInfo.Version -lt [version]"22.04") {
    throw "The selected distribution must be Ubuntu 22.04 or later; detected '$($linuxInfo.Id) $($linuxInfo.Version)'."
}
if ($linuxInfo.UserId -eq 0) {
    throw "The WSL default Linux user is root. Complete Ubuntu's first-run setup and create a non-root Linux user, then rerun this installer."
}
if ($linuxInfo.Init -ne "systemd") {
    throw "systemd is not PID 1 in '$DistroName'. Enable systemd for this distro and restart WSL before installing the OpenClaw Gateway service."
}

if (-not $SkipOllama) {
    if (Test-WslCommand -Command "command -v ollama >/dev/null 2>&1") {
        Write-Host "Ollama is already installed in Ubuntu."
    } else {
        Write-Host "Installing Ollama in Ubuntu. Ubuntu may prompt for your Linux sudo password."
        $null = Invoke-WslCommand -Arguments @(
            "--distribution", $DistroName,
            "--exec", "bash", "-lc",
            "set -o pipefail; curl -fsSL --proto '=https' --tlsv1.2 https://ollama.com/install.sh | sh"
        )
    }

    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "sudo", "systemctl", "enable", "--now", "ollama"
    )
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc",
        'for ((attempt=0; attempt<30; attempt++)); do if curl -fsS http://127.0.0.1:11434/api/tags >/dev/null; then exit 0; fi; sleep 2; done; echo "Ollama API did not become ready at http://127.0.0.1:11434/api/tags." >&2; exit 1'
    )

    if (-not $SkipModelDownload) {
        Write-Host "Downloading $OllamaModel through Ollama..."
        $null = Invoke-WslCommand -Arguments @(
            "--distribution", $DistroName,
            "--exec", "ollama", "pull", $OllamaModel
        )
    }
}

if (Test-WslCommand -Command "command -v openclaw >/dev/null 2>&1") {
    Write-Host "OpenClaw is already installed in Ubuntu."
} else {
    Write-Host "Installing OpenClaw using the official Linux installer."
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc",
        "set -o pipefail; curl -fsSL --proto '=https' --tlsv1.2 https://openclaw.ai/install.sh | bash -s -- --no-onboard"
    )
}

$null = Invoke-WslCommand -Arguments @(
    "--distribution", $DistroName,
    "--exec", "bash", "-lc", "openclaw --version"
)

$configExists = Test-WslCommand -Command 'test -f "$HOME/.openclaw/openclaw.json"'
if (-not $configExists -and -not $SkipOnboarding) {
    Write-Host "Starting OpenClaw onboarding. Choose a provider and model; Ollama is available if installed."
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc", "openclaw onboard --install-daemon"
    )
    $configExists = Test-WslCommand -Command 'test -f "$HOME/.openclaw/openclaw.json"'
    if (-not $configExists) {
        throw "OpenClaw onboarding completed without creating ~/.openclaw/openclaw.json. Rerun onboarding manually with: wsl -d $DistroName -- openclaw onboard --install-daemon"
    }
} elseif ($configExists) {
    Write-Host "Existing OpenClaw configuration found; leaving it unchanged."
}

if ($configExists) {
    Write-Host "Running OpenClaw diagnostics..."
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc", "openclaw doctor"
    )
    Write-Host "Starting and checking the Gateway..."
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc", "openclaw gateway start"
    )
    $null = Invoke-WslCommand -Arguments @(
        "--distribution", $DistroName,
        "--exec", "bash", "-lc", "openclaw gateway status"
    )
} elseif ($SkipOnboarding) {
    Write-Host "Onboarding skipped. Run: wsl -d $DistroName -- openclaw onboard --install-daemon"
}

Write-Host ""
Write-Host "OpenClaw WSL installation completed."
Write-Host "Dashboard: http://localhost:18789"
Write-Host "Open the dashboard with: wsl -d $DistroName -- openclaw dashboard"
Write-Host "Check the Gateway with: wsl -d $DistroName -- openclaw gateway status"
if (-not $SkipOllama -and $SkipModelDownload) {
    Write-Host "Pull a local model later with: wsl -d $DistroName -- ollama pull $OllamaModel"
}

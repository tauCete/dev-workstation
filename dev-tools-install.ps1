# Version: 20261005.003
# Language: PowerShell
# Description: Hardened script to provision a new developer workstation on Windows.

$ErrorActionPreference = "Stop"

# Use a more reliable log path and fallback if the default path is unavailable
$preferredLogDir = "C:\t\logs"
$logDir = $preferredLogDir

try {
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    if (-not (Test-Path $logDir)) {
        throw "Unable to create log directory: $logDir"
    }
    $testFile = Join-Path $logDir "write-test-$PID.txt"
    Set-Content -Path $testFile -Value "log test" -Force
    Remove-Item $testFile -Force
} catch {
    $fallbackLogDir = Join-Path $env:TEMP "dev-workstation-logs"
    if (-not (Test-Path $fallbackLogDir)) {
        New-Item -ItemType Directory -Path $fallbackLogDir -Force | Out-Null
    }
    $logDir = $fallbackLogDir
}

$logFile = Join-Path $logDir ("install-" + (Get-Date -Format "yyyy-MM-dd_HH-mm-ss") + ".log")

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "[$timestamp] [$Level] $Message"

    try {
        Add-Content -Path $logFile -Value $logMessage
    } catch {
        # Best effort fallback if logging fails for any reason
        Write-Host $logMessage
    }

    Write-Host $logMessage
}

function Ensure-Admin {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $isAdmin) {
        Write-Host "This script must be run as Administrator." -ForegroundColor Red
        exit 1
    }
}

function Ensure-Winget {
    $wingetCmd = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $wingetCmd) {
        Write-Log "winget was not found on PATH. Please install App Installer/Winget and try again." -Level "ERROR"
        exit 1
    }
}

function Get-Wsl2PrerequisiteStatus {
    $requiredFeatures = @(
        "Microsoft-Windows-Subsystem-Linux",
        "VirtualMachinePlatform"
    )
    $featureStates = foreach ($featureName in $requiredFeatures) {
        $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName -ErrorAction Stop
        [pscustomobject]@{
            Name  = $featureName
            State = $feature.State.ToString()
        }
    }

    $allFeaturesEnabledOrPending = @(
        $featureStates | Where-Object {
            $_.State -eq "Enabled" -or $_.State -eq "EnablePending"
        }
    ).Count -eq $requiredFeatures.Count

    return [pscustomobject]@{
        IsEnabled      = @($featureStates | Where-Object { $_.State -eq "Enabled" }).Count -eq $requiredFeatures.Count
        RestartPending = $allFeaturesEnabledOrPending -and @($featureStates | Where-Object { $_.State -eq "EnablePending" }).Count -gt 0
        FeatureStates  = $featureStates
    }
}

function Install-Wsl2Prerequisites {
    $wslCommand = Get-Command wsl.exe -CommandType Application -ErrorAction SilentlyContinue
    if (-not $wslCommand) {
        throw "wsl.exe was not found. Update Windows or install the Windows Subsystem for Linux, then rerun this script."
    }

    Write-Log "Enabling the Windows Subsystem for Linux and Virtual Machine Platform features..." -Level "INFO"
    $output = & $wslCommand.Source --install --no-distribution 2>&1
    $exitCode = $LASTEXITCODE
    if ($output) {
        Write-Log ($output | Out-String).Trim() -Level "INFO"
    }
    if ($exitCode -ne 0) {
        throw "wsl --install --no-distribution failed with exit code $exitCode."
    }

    $status = Get-Wsl2PrerequisiteStatus
    if ($status.IsEnabled) {
        Write-Log "WSL2 Windows features are enabled." -Level "INFO"
        return $false
    }
    if ($status.RestartPending) {
        Write-Log "WSL2 feature activation is pending a Windows restart." -Level "WARNING"
        return $true
    }

    $states = $status.FeatureStates | ForEach-Object { "$($_.Name)=$($_.State)" }
    throw "WSL2 features were not enabled after running the WSL installer: $($states -join ', '). Restart Windows if requested, then rerun this script."
}

function Test-PackageInstalled {
    param(
        [Parameter(Mandatory = $true)][string]$PackageId
    )

    $output = & winget list --id $PackageId --exact --accept-source-agreements 2>&1

    # winget often returns exit code 0 even when no package is found; parse the output instead
    $match = ($output | Out-String) -match "(?im)^\s*.*?\b$([regex]::Escape($PackageId))\s+"

    return $match
}

function Get-LatestPythonPackageId {
    $searchOutput = & winget search --id Python.Python.3 --source winget --accept-source-agreements --disable-interactivity 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to search the Winget source for Python 3 packages: $($searchOutput | Out-String)"
    }

    $pythonMinorVersions = [regex]::Matches(
        ($searchOutput | Out-String),
        '(?m)\bPython\.Python\.3\.(\d+)\s+'
    ) | ForEach-Object { [int]$_.Groups[1].Value }

    if (-not $pythonMinorVersions) {
        throw "No Python 3 versioned packages were found in the Winget source."
    }

    $latestMinorVersion = ($pythonMinorVersions | Measure-Object -Maximum).Maximum
    $packageId = "Python.Python.3.$latestMinorVersion"
    Write-Log "Latest Python package found: $packageId" -Level "INFO"
    return $packageId
}

function Get-FnmExecutablePath {
    $currentPathEntries = @($env:Path -split ';')
    $persistedPathEntries = @(
        [Environment]::GetEnvironmentVariable("Path", "User") -split ';'
        [Environment]::GetEnvironmentVariable("Path", "Machine") -split ';'
    )

    foreach ($pathEntry in $persistedPathEntries) {
        if ($pathEntry -and $currentPathEntries -notcontains $pathEntry) {
            $env:Path = "$env:Path;$pathEntry"
            $currentPathEntries += $pathEntry
        }
    }

    $fnmCommand = Get-Command fnm -CommandType Application -ErrorAction SilentlyContinue
    if ($fnmCommand) {
        return $fnmCommand.Source
    }

    if ($env:LOCALAPPDATA) {
        $wingetLinkPath = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\fnm.exe"
        if (Test-Path $wingetLinkPath) {
            return $wingetLinkPath
        }
    }

    return $null
}

function Invoke-FnmCommand {
    param(
        [Parameter(Mandatory = $true)][string]$ExecutablePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $output = & $ExecutablePath @Arguments 2>&1
        $exitCode = $LASTEXITCODE
        return [pscustomobject]@{
            ExitCode = $exitCode
            Output   = @($output)
        }
    } catch {
        return [pscustomobject]@{
            ExitCode = 1
            Output   = @($PSItem.Exception.Message)
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Get-FnmLatestLtsStatus {
    param(
        [Parameter(Mandatory = $true)][string]$FnmExecutable
    )

    $latestLtsResult = Invoke-FnmCommand -ExecutablePath $FnmExecutable -Arguments @("list-remote", "--lts", "--latest")
    if ($latestLtsResult.ExitCode -ne 0) {
        return [pscustomobject]@{
            CanCheck       = $false
            LatestVersion  = $null
            IsInstalled    = $false
            IsDefault      = $false
            ErrorMessage   = $latestLtsResult.Output | Out-String
        }
    }

    $latestMatch = [regex]::Match(($latestLtsResult.Output | Out-String), '(?i)\bv?(\d+\.\d+\.\d+)\b')
    if (-not $latestMatch.Success) {
        return [pscustomobject]@{
            CanCheck       = $false
            LatestVersion  = $null
            IsInstalled    = $false
            IsDefault      = $false
            ErrorMessage   = "fnm did not return a valid latest LTS version: $($latestLtsResult.Output | Out-String)"
        }
    }
    $latestVersion = $latestMatch.Groups[1].Value

    $installedVersionsResult = Invoke-FnmCommand -ExecutablePath $FnmExecutable -Arguments @("list")
    if ($installedVersionsResult.ExitCode -ne 0) {
        return [pscustomobject]@{
            CanCheck       = $false
            LatestVersion  = $latestVersion
            IsInstalled    = $false
            IsDefault      = $false
            ErrorMessage   = $installedVersionsResult.Output | Out-String
        }
    }

    $installedVersions = [regex]::Matches(
        ($installedVersionsResult.Output | Out-String),
        '(?i)\bv?(\d+\.\d+\.\d+)\b'
    ) | ForEach-Object { $_.Groups[1].Value }

    $defaultVersionResult = Invoke-FnmCommand -ExecutablePath $FnmExecutable -Arguments @("default")
    if ($defaultVersionResult.ExitCode -ne 0) {
        return [pscustomobject]@{
            CanCheck       = $false
            LatestVersion  = $latestVersion
            IsInstalled    = $installedVersions -contains $latestVersion
            IsDefault      = $false
            ErrorMessage   = $defaultVersionResult.Output | Out-String
        }
    }

    $defaultMatch = [regex]::Match(($defaultVersionResult.Output | Out-String), '(?i)\bv?(\d+\.\d+\.\d+)\b')
    $defaultVersion = if ($defaultMatch.Success) { $defaultMatch.Groups[1].Value } else { $null }

    return [pscustomobject]@{
        CanCheck       = $true
        LatestVersion  = $latestVersion
        IsInstalled    = $installedVersions -contains $latestVersion
        IsDefault      = $defaultVersion -eq $latestVersion
        ErrorMessage   = $null
    }
}

function Install-LatestNodeLts {
    $fnmExecutable = Get-FnmExecutablePath
    if (-not $fnmExecutable) {
        Write-Log "fnm was not found after its installation; cannot install Node.js LTS." -Level "ERROR"
        return $false
    }

    $profilePath = $PROFILE.CurrentUserCurrentHost
    $profileDirectory = Split-Path -Parent $profilePath
    $profileLine = "fnm env --use-on-cd --shell powershell | Out-String | Invoke-Expression"

    try {
        if (-not (Test-Path $profileDirectory)) {
            New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null
        }
        if (-not (Test-Path $profilePath)) {
            New-Item -ItemType File -Path $profilePath -Force | Out-Null
        }

        $profileContent = Get-Content -Path $profilePath -Raw
        if ([string]::IsNullOrEmpty($profileContent) -or $profileContent.IndexOf($profileLine, [StringComparison]::Ordinal) -lt 0) {
            Add-Content -Path $profilePath -Value "`r`n$profileLine"
            Write-Log "Added fnm initialization to the PowerShell profile: $profilePath" -Level "INFO"
        } else {
            Write-Log "fnm initialization is already present in the PowerShell profile." -Level "INFO"
        }
    } catch {
        Write-Log "Unable to configure fnm in the PowerShell profile: $($PSItem.Exception.Message)" -Level "ERROR"
        return $false
    }

    $fnmEnvironment = Invoke-FnmCommand -ExecutablePath $fnmExecutable -Arguments @("env", "--use-on-cd", "--shell", "powershell")
    if ($fnmEnvironment.ExitCode -ne 0) {
        Write-Log "Unable to initialize fnm for this PowerShell session: $($fnmEnvironment.Output | Out-String)" -Level "ERROR"
        return $false
    }

    try {
        Invoke-Expression ($fnmEnvironment.Output | Out-String)
    } catch {
        Write-Log "Unable to apply fnm's PowerShell environment: $($PSItem.Exception.Message)" -Level "ERROR"
        return $false
    }

    Write-Log "Installing the latest Node.js LTS using fnm..." -Level "INFO"
    $installResult = Invoke-FnmCommand -ExecutablePath $fnmExecutable -Arguments @("install", "--lts", "--use")
    if ($installResult.ExitCode -ne 0) {
        Write-Log "fnm failed to install Node.js LTS with exit code $($installResult.ExitCode)." -Level "ERROR"
        Write-Log ($installResult.Output | Out-String) -Level "ERROR"
        return $false
    }

    $nodeVersionResult = Invoke-FnmCommand -ExecutablePath $fnmExecutable -Arguments @("current")
    if ($nodeVersionResult.ExitCode -ne 0) {
        Write-Log "Unable to determine the active Node.js version: $($nodeVersionResult.Output | Out-String)" -Level "ERROR"
        return $false
    }

    $nodeVersionMatch = [regex]::Match(($nodeVersionResult.Output | Out-String), '(?m)^\s*(v?\d+\.\d+\.\d+)')
    if (-not $nodeVersionMatch.Success) {
        Write-Log "fnm did not report a valid active Node.js version: $($nodeVersionResult.Output | Out-String)" -Level "ERROR"
        return $false
    }
    $nodeVersion = $nodeVersionMatch.Groups[1].Value

    $defaultResult = Invoke-FnmCommand -ExecutablePath $fnmExecutable -Arguments @("default", $nodeVersion)
    if ($defaultResult.ExitCode -ne 0) {
        Write-Log "Unable to set Node.js $nodeVersion as fnm's default: $($defaultResult.Output | Out-String)" -Level "ERROR"
        return $false
    }

    Write-Log "Node.js $nodeVersion is installed and set as fnm's default LTS version." -Level "INFO"
    return $true
}

function Install-PackageWithRetry {
    param(
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$PackageName,
        [int]$MaxAttempts = 3
    )

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        Write-Log "Checking installation status for $PackageName (ID: $PackageId)..." -Level "DEBUG"

        if (Test-PackageInstalled -PackageId $PackageId) {
            Write-Log "$PackageName is already installed (skipped)." -Level "INFO"
            return $true
        }

        Write-Log "Installing $PackageName (attempt $attempt/$MaxAttempts)..." -Level "INFO"
        Write-Host "Installing $PackageName..." -ForegroundColor Green

        $installStart = Get-Date

        try {
            & winget install `
                --id $PackageId `
                --exact `
                --silent `
                --accept-package-agreements `
                --accept-source-agreements `
                --disable-interactivity `
                --source winget 2>&1 | Tee-Object -Variable installOutput

            $exitCode = $LASTEXITCODE

            $duration = ((Get-Date) - $installStart).TotalSeconds

            if ($exitCode -eq 0) {
                if (Test-PackageInstalled -PackageId $PackageId) {
                    Write-Log "Successfully installed $PackageName in $([math]::Round($duration, 2))s" -Level "INFO"
                    return $true
                }

                Write-Log "winget reported success for $PackageName, but package was not detected afterward." -Level "WARNING"
            } else {
                Write-Log "Install attempt failed for $PackageName with exit code $exitCode" -Level "ERROR"
                if ($installOutput) {
                    Write-Log ($installOutput | Out-String) -Level "ERROR"
                }
            }
        } catch {
            $exceptionMsg = $PSItem.Exception.Message
            Write-Log "Exception during install of $PackageName - $exceptionMsg" -Level "ERROR"
        }

        if ($attempt -lt $MaxAttempts) {
            $sleepSeconds = 5 * $attempt
            Write-Log "Retrying $PackageName in ${sleepSeconds}s..." -Level "WARNING"
            Start-Sleep -Seconds $sleepSeconds
        } else {
            Write-Log "Failed to install $PackageName after $MaxAttempts attempts." -Level "ERROR"
            return $false
        }
    }

    return $false
}

function Show-Summary {
    param(
        [System.Collections.Generic.List[object]]$Results
    )

    $completed = @($Results | Where-Object { $_.Succeeded -eq $true -and $_.Skipped -ne $true }).Count
    $skipped = @($Results | Where-Object { $_.Skipped -eq $true }).Count
    $failed = @($Results | Where-Object { $_.Succeeded -eq $false }).Count

    Write-Log "Installation summary: $completed completed, $skipped skipped, $failed failed." -Level "INFO"
    Write-Host ""
    Write-Host "Installation summary: $completed completed, $skipped skipped, $failed failed." -ForegroundColor Cyan
}

# Main flow
Ensure-Admin
Ensure-Winget
$wsl2Status = Get-Wsl2PrerequisiteStatus
$wsl2SetupNeeded = -not ($wsl2Status.IsEnabled -or $wsl2Status.RestartPending)
$latestPythonPackageId = Get-LatestPythonPackageId

Write-Log "Starting developer workstation provisioning..." -Level "INFO"
Write-Log "Log file: $logFile" -Level "INFO"

if ($wsl2SetupNeeded) {
    Write-Host "Will enable the Windows Subsystem for Linux and Virtual Machine Platform features for WSL2." -ForegroundColor Yellow
    Write-Log "WSL2 Windows features are not enabled and will be prepared if installation is confirmed." -Level "INFO"
} elseif ($wsl2Status.RestartPending) {
    Write-Host "WSL2 feature activation is pending a Windows restart." -ForegroundColor Yellow
    Write-Log "WSL2 feature activation is pending a Windows restart." -Level "WARNING"
} else {
    Write-Host "WSL2 Windows features are already enabled (will be skipped)." -ForegroundColor DarkGray
    Write-Log "WSL2 Windows features are already enabled and will be skipped." -Level "INFO"
}

# List of tools to install via winget
# Use explicit Winget IDs; Python is resolved from the current catalog.
$tools = @(
    @{ Id = "Microsoft.VisualStudioCode"; Name = "Visual Studio Code" },
    @{ Id = "Git.Git"; Name = "Git" },
    @{ Id = $latestPythonPackageId; Name = "Python $($latestPythonPackageId -replace '^Python\.Python\.', '')" },
    @{ Id = "Schniz.fnm"; Name = "fnm (Node.js version manager)" },
    @{ Id = "Obsidian.Obsidian"; Name = "Obsidian" }
)

# Future consideration: consider using Chocolatey for enterprise environments.
# For now, staying with winget for personal single-person use.
Write-Log "Checking installation status for $($tools.Count) tools..." -Level "INFO"

Write-Host ""
Write-Host "Package check results:" -ForegroundColor Cyan
foreach ($tool in $tools) {
    $tool.Installed = Test-PackageInstalled -PackageId $tool.Id

    if ($tool.Installed) {
        Write-Host "Already installed (will be skipped): $($tool.Name)" -ForegroundColor DarkGray
        Write-Log "$($tool.Name) is already installed and will be skipped." -Level "INFO"
    } else {
        Write-Host "Will be installed: $($tool.Name)" -ForegroundColor Yellow
        Write-Log "$($tool.Name) is not installed and will be installed if confirmed." -Level "INFO"
    }
}

$nodeLtsNeedsInstall = $true
$fnmExecutable = Get-FnmExecutablePath
if ($fnmExecutable) {
    $nodeLtsStatus = Get-FnmLatestLtsStatus -FnmExecutable $fnmExecutable
    if ($nodeLtsStatus.CanCheck -and $nodeLtsStatus.IsInstalled -and $nodeLtsStatus.IsDefault) {
        $nodeLtsNeedsInstall = $false
        Write-Host "Node.js latest LTS v$($nodeLtsStatus.LatestVersion) is installed and default (will be skipped)." -ForegroundColor DarkGray
        Write-Log "Node.js latest LTS v$($nodeLtsStatus.LatestVersion) is already installed and default; it will be skipped." -Level "INFO"
    } elseif ($nodeLtsStatus.CanCheck) {
        Write-Host "Will install or update Node.js to the latest LTS v$($nodeLtsStatus.LatestVersion) with fnm." -ForegroundColor Yellow
        Write-Log "Node.js latest LTS v$($nodeLtsStatus.LatestVersion) is not both installed and default; it will be installed or updated if confirmed." -Level "INFO"
    } else {
        Write-Host "Could not verify the installed Node.js LTS; will check and install the latest LTS with fnm." -ForegroundColor Yellow
        Write-Log "Could not verify the installed Node.js LTS: $($nodeLtsStatus.ErrorMessage)" -Level "WARNING"
    }
} else {
    Write-Host "Will install fnm, then install the latest Node.js LTS with fnm." -ForegroundColor Yellow
    Write-Log "fnm is not currently available; the latest Node.js LTS will be installed after fnm if confirmed." -Level "INFO"
}

$confirmation = Read-Host -Prompt "Continue (Y) or N"
if ($confirmation -ine "Y") {
    Write-Log "Installation cancelled by user. No packages were installed." -Level "INFO"
    exit 0
}

Write-Log "User confirmed installation. Processing $($tools.Count) tools..." -Level "INFO"

$results = New-Object System.Collections.Generic.List[object]
$wsl2RestartRequired = $wsl2Status.RestartPending
if ($wsl2SetupNeeded) {
    $wsl2RestartRequired = Install-Wsl2Prerequisites
    $results.Add([pscustomobject]@{
        Name      = "WSL2 Windows features"
        PackageId = "wsl --install --no-distribution"
        Succeeded = $true
        Skipped   = $false
    })
} else {
    $results.Add([pscustomobject]@{
        Name      = "WSL2 Windows features"
        PackageId = "wsl --install --no-distribution"
        Succeeded = $true
        Skipped   = $true
    })
}

$fnmPackageSucceeded = $false

foreach ($tool in $tools) {
    $installCount = $results.Count + 1
    Write-Log "[$installCount/$($tools.Count)] Processing $($tool.Name)..." -Level "INFO"

    if ($tool.Installed) {
        Write-Log "$($tool.Name) was already installed during preflight (skipped)." -Level "INFO"
        $succeeded = $true
        $skipped = $true
    } else {
        $succeeded = Install-PackageWithRetry -PackageId $tool.Id -PackageName $tool.Name -MaxAttempts 3
        $skipped = $false
    }

    if ($tool.Id -eq "Schniz.fnm") {
        $fnmPackageSucceeded = $succeeded
    }

    $results.Add([pscustomobject]@{
        Name      = $tool.Name
        PackageId = $tool.Id
        Succeeded = $succeeded
        Skipped   = $skipped
    })
}

if (-not $nodeLtsNeedsInstall) {
    Write-Log "Skipping Node.js LTS; the latest LTS is already installed and is fnm's default." -Level "INFO"
    $nodeLtsSucceeded = $true
    $nodeLtsSkipped = $true
} elseif ($fnmPackageSucceeded) {
    $nodeLtsSucceeded = Install-LatestNodeLts
    $nodeLtsSkipped = $false
} else {
    Write-Log "Skipping Node.js LTS installation because fnm was not installed successfully." -Level "ERROR"
    $nodeLtsSucceeded = $false
    $nodeLtsSkipped = $false
}

$results.Add([pscustomobject]@{
    Name      = "Node.js latest LTS (via fnm)"
    PackageId = "fnm install --lts"
    Succeeded = $nodeLtsSucceeded
    Skipped   = $nodeLtsSkipped
})

Show-Summary -Results $results

if ($wsl2RestartRequired) {
    Write-Log "Restart Windows to complete WSL2 feature activation before installing an Ubuntu distro." -Level "WARNING"
    Write-Host "Restart Windows to complete WSL2 feature activation before installing an Ubuntu distro." -ForegroundColor Yellow
}

Write-Log "Developer workstation setup complete!" -Level "INFO"
Write-Host "Developer workstation setup complete!" -ForegroundColor Cyan
Write-Host "Log file saved to: $logFile" -ForegroundColor Cyan

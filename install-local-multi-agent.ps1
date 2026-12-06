param(
    [switch]$SkipModelDownload
)

$ErrorActionPreference = "Stop"

$packageIds = @(
    "Ollama.Ollama"
)

$winget = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue
if (-not $winget) {
    throw "winget was not found. Install or update App Installer, then run this script again."
}

function Test-WingetPackageInstalled {
    param(
        [Parameter(Mandatory = $true)][string]$PackageId
    )

    $output = & $winget.Source list --id $PackageId --exact --source winget --accept-source-agreements --disable-interactivity 2>&1
    $exitCode = $LASTEXITCODE
    $outputText = $output | Out-String
    if ($exitCode -ne 0 -and $outputText -notmatch "(?i)no installed package found|no package found matching") {
        throw "winget could not check package '$PackageId': $outputText"
    }

    return $outputText -match "(?im)^\s*.*?\b$([regex]::Escape($PackageId))\s+"
}

function Update-ProcessPath {
    $pathEntries = @(
        $env:Path -split ";"
        [Environment]::GetEnvironmentVariable("Path", "User") -split ";"
        [Environment]::GetEnvironmentVariable("Path", "Machine") -split ";"
    ) | Where-Object { $_ } | Select-Object -Unique
    $env:Path = $pathEntries -join ";"
}

function Get-PythonRuntime {
    $pyLauncher = Get-Command py -CommandType Application -ErrorAction SilentlyContinue
    if ($pyLauncher) {
        $version = (& $pyLauncher.Source -3 -c "import sys; print(str(sys.version_info.major) + '.' + str(sys.version_info.minor))" 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $version -match '^3\.\d+$') {
            return [pscustomobject]@{
                Executable = $pyLauncher.Source
                Arguments  = @("-3")
                Version    = $version
            }
        }
    }

    $pythonCommand = Get-Command python -CommandType Application -ErrorAction SilentlyContinue
    if ($pythonCommand) {
        $version = (& $pythonCommand.Source -c "import sys; print(str(sys.version_info.major) + '.' + str(sys.version_info.minor))" 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $version -match '^3\.\d+$') {
            return [pscustomobject]@{
                Executable = $pythonCommand.Source
                Arguments  = @()
                Version    = $version
            }
        }
    }

    return $null
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-DeveloperToolsSetup {
    $developerToolsScript = Join-Path $PSScriptRoot "dev-tools-install.ps1"
    if (-not (Test-Path $developerToolsScript)) {
        throw "The prerequisite script was not found: $developerToolsScript"
    }

    $shellPath = (Get-Process -Id $PID).Path
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $developerToolsScript + '"'

    if (Test-IsAdministrator) {
        & $shellPath -NoProfile -ExecutionPolicy Bypass -File $developerToolsScript
        $exitCode = $LASTEXITCODE
    } else {
        Write-Host "An elevated PowerShell window may open to run the developer-tools installer."
        try {
            $process = Start-Process -FilePath $shellPath -ArgumentList $arguments -Verb RunAs -Wait -PassThru
            $exitCode = $process.ExitCode
        } catch {
            throw "Could not start dev-tools-install.ps1. Check the elevation request and try again. $($PSItem.Exception.Message)"
        }
    }

    if ($exitCode -ne 0) {
        throw "dev-tools-install.ps1 did not complete successfully (exit code $exitCode). Fix the reported issue, then run this script again."
    }
}

function Get-RequiredPythonRuntime {
    while ($true) {
        Update-ProcessPath
        $pythonRuntime = Get-PythonRuntime
        if ($pythonRuntime) {
            Write-Host "Using Python $($pythonRuntime.Version)."
            return $pythonRuntime
        }

        Write-Warning "Python is not detected. Choose (R) to run dev-tools-install.ps1 and resume this script, or (A) to abort if you believe Python is already installed and want to troubleshoot."
        $choice = Read-Host "Run prerequisite installer (R) or Abort (A)"
        if ($choice -match '^(?i)A$') {
            throw "Setup aborted. Check the Python installation and PATH, then run this script again."
        }
        if ($choice -notmatch '^(?i)R$') {
            Write-Host "Enter R to run the prerequisite installer or A to abort."
            continue
        }

        Invoke-DeveloperToolsSetup
        Update-ProcessPath
        $pythonRuntime = Get-PythonRuntime
        if ($pythonRuntime) {
            Write-Host "Python $($pythonRuntime.Version) detected. Resuming multi-agent setup."
            return $pythonRuntime
        }

        Write-Warning "Python is still not detected after dev-tools-install.ps1 completed. You can troubleshoot the installation and choose R to run it again, or A to abort."
    }
}

$pythonRuntime = Get-RequiredPythonRuntime

$packagesToInstall = @()
foreach ($packageId in $packageIds) {
    if (Test-WingetPackageInstalled -PackageId $packageId) {
        Write-Host "Already installed: $packageId"
    } else {
        $packagesToInstall += $packageId
        Write-Host "Will install: $packageId"
    }
}

Write-Host ""
Write-Host "This setup uses Python $($pythonRuntime.Version) to create a repository-local .venv,"
Write-Host "installs LangGraph and Microsoft Agent Framework (Python), and installs Ollama."
if (-not $SkipModelDownload) {
    Write-Host "Unless -SkipModelDownload is specified, it also downloads qwen3:14b."
}
if ((Read-Host "Continue (Y/N)?") -ine "Y") {
    Write-Host "Setup cancelled. No changes were made."
    exit 0
}

foreach ($packageId in $packagesToInstall) {
    Write-Host "Installing $packageId..."
    $output = & $winget.Source install --id $packageId --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "winget failed to install '$packageId' (exit code $exitCode): $($output | Out-String)"
    }
}

$venvPath = Join-Path $PSScriptRoot ".venv"
$venvPython = Join-Path $venvPath "Scripts\python.exe"
if (Test-Path $venvPython) {
    & $venvPython -c "import sys; print(str(sys.version_info.major) + '.' + str(sys.version_info.minor))"
    if ($LASTEXITCODE -ne 0) {
        throw "The existing .venv Python is not usable. Resolve the environment issue, then rerun this script."
    }
    Write-Host "Reusing the existing .venv."
} else {
    $pythonArgs = $pythonRuntime.Arguments
    & $pythonRuntime.Executable @pythonArgs -m venv $venvPath
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to create the virtual environment at '$venvPath'."
    }
}

Write-Host "Installing Python packages into $venvPath..."
& $venvPython -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) {
    throw "Failed to upgrade pip in the local virtual environment."
}

& $venvPython -m pip install langgraph langchain-ollama
if ($LASTEXITCODE -ne 0) {
    throw "Failed to install LangGraph and its Ollama integration."
}

& $venvPython -m pip install --pre agent-framework-ollama
if ($LASTEXITCODE -ne 0) {
    throw "Failed to install Microsoft Agent Framework's Ollama integration."
}

& $venvPython -c "import langgraph; import langchain_ollama; import agent_framework.ollama"
if ($LASTEXITCODE -ne 0) {
    throw "The installed agent framework packages did not pass their import check."
}

if (-not $SkipModelDownload) {
    $ollama = Get-Command ollama -CommandType Application -ErrorAction SilentlyContinue
    if (-not $ollama) {
        throw "Ollama was installed but its CLI was not found. Open a new PowerShell window and rerun this script."
    }

    $apiReady = $false
    try {
        Invoke-RestMethod -Uri "http://localhost:11434/api/tags" -TimeoutSec 5 | Out-Null
        $apiReady = $true
    } catch {
        $null = Start-Process -FilePath $ollama.Source -ArgumentList "serve" -WindowStyle Hidden -PassThru
    }

    if (-not $apiReady) {
        for ($attempt = 0; $attempt -lt 30; $attempt++) {
            Start-Sleep -Seconds 2
            try {
                Invoke-RestMethod -Uri "http://localhost:11434/api/tags" -TimeoutSec 5 | Out-Null
                $apiReady = $true
                break
            } catch {
                continue
            }
        }
    }
    if (-not $apiReady) {
        throw "Ollama's local API did not become available at http://localhost:11434."
    }

    Write-Host "Downloading qwen3:14b. This can take a while and requires substantial disk space..."
    & $ollama.Source pull qwen3:14b
    if ($LASTEXITCODE -ne 0) {
        throw "Ollama failed to download qwen3:14b."
    }
}

Write-Host ""
Write-Host "Local multi-agent setup completed."
Write-Host "Activate the project environment with: .\.venv\Scripts\Activate.ps1"
Write-Host "Microsoft Agent Framework uses its native Ollama provider; LangGraph uses langchain-ollama."

# dev-workstation

Scripts and tools for provisioning and deploying a developer workstation.

## `dev-tools-install.ps1`

`dev-tools-install.ps1` provisions developer tools on Windows using Winget.

### What it installs

- Visual Studio Code
- Git
- The highest available versioned Python 3 package in the Winget catalog
- fnm, the Node.js version manager, followed by the latest Node.js LTS release
- Obsidian

The script does not install Node.js directly through Winget. It installs fnm, uses `fnm install --lts --use` to install and activate the latest LTS version, sets that version as fnm's default, and adds fnm initialization with automatic project-version switching to the current user's PowerShell profile.

### How to run

Run PowerShell as Administrator, then execute the local script:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\dev-tools-install.ps1
```

Alternatively, download and run the script from an elevated PowerShell session:

```powershell
iex (New-Object Net.WebClient).DownloadString('https://raw.githubusercontent.com/tauCete/dev-workstation/main/dev-tools-install.ps1')
```

Before installing anything, the script checks which Winget packages are already installed and reports what it plans to install. When fnm is available, it compares the latest remote LTS version with the locally installed and default Node.js versions; if they match, Node.js is reported as already installed and skipped. Otherwise, the script reports that it will install or update Node.js through fnm. The script proceeds only when the user enters `Y` at the `Continue (Y) or N` prompt; any other response cancels.

### Requirements and behavior

- Windows 10 or 11, PowerShell, and Winget must be available.
- The script must run as Administrator.
- An internet connection is needed to search Winget, check the latest Node.js LTS, and download missing software.
- Existing Winget packages are reported as skipped; missing packages are installed after confirmation.
- Python selection searches the `Python.Python.3.*` Winget IDs and chooses the highest available Python 3 minor version.
- fnm is added to the current user's PowerShell profile. With its `--use-on-cd` integration, fnm can switch versions when entering a project that has a `.node-version` or `.nvmrc` file.
- The final summary reports completed actions, skipped packages, and failures separately.
- Timestamped logs are saved under `C:\t\logs`; if that location is unavailable, the script uses `%TEMP%\dev-workstation-logs`.

The script does not currently install Docker Desktop or Postman.

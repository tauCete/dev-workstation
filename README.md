# dev-workstation

Scripts and tools for provisioning and deploying a developer workstation.

## `dev-tools-install.ps1`

`dev-tools-install.ps1` provisions developer tools on Windows using Winget.

It also prepares the Windows features required by WSL2 by running
`wsl --install --no-distribution` when they are not already enabled. This does
not install a Linux distribution or create a Windows or Linux user. If Windows
reports that a restart is required, restart before installing the WSL
distribution.
The design intention here is to later create a non-admin windows user and install a ubuntu distribution with that account. This will ensure the linux distro and anything run in it doesn't elevate to an admin on the host computer.

### What it installs

- Visual Studio Code
- Git
- The highest available versioned Python 3 package in the Winget catalog
- fnm, the Node.js version manager, followed by the latest Node.js LTS release
- Obsidian
- WSL2 Windows features (when needed; no Linux distribution is installed)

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
- WSL2 setup enables the Windows Subsystem for Linux and Virtual Machine Platform features. The script does not restart Windows automatically.
- An internet connection is needed to search Winget, check the latest Node.js LTS, and download missing software.
- Existing Winget packages are reported as skipped; missing packages are installed after confirmation.
- Python selection searches the `Python.Python.3.*` Winget IDs and chooses the highest available Python 3 minor version.
- fnm is added to the current user's PowerShell profile. With its `--use-on-cd` integration, fnm can switch versions when entering a project that has a `.node-version` or `.nvmrc` file.
- The final summary reports completed actions, skipped packages, and failures separately.
- Timestamped logs are saved under `C:\t\logs`; if that location is unavailable, the script uses `%TEMP%\dev-workstation-logs`.

The script does not currently install Docker Desktop or Postman.

## `install-openclaw-wsl.ps1`

`install-openclaw-wsl.ps1` deploys OpenClaw in a dedicated Ubuntu WSL2
distribution. It is designed to run **after** the one-time Windows WSL2
preparation, while signed in as the dedicated **standard Windows user**. It
does not create that Windows account or require Docker.

Recommended order:

1. Run `dev-tools-install.ps1` from an elevated PowerShell session and restart
   Windows if requested.
2. Create the dedicated standard Windows account and sign into it.
3. Run this installer from a regular, non-elevated PowerShell session under
   that account.

By default, the script installs Ubuntu 24.04 under the current Windows account
if it is not already present, installs Ollama inside Ubuntu, downloads
`qwen3:14b`, installs OpenClaw using its official Linux installer, runs
interactive onboarding, and verifies the Gateway. Ubuntu's first launch may
ask you to create a Linux username and password. Run the script again after
finishing that setup if it does not continue automatically.

```powershell
.\install-openclaw-wsl.ps1
```

The script requires WSL2, Ubuntu 22.04 or later, a non-root Linux default user,
and systemd in the distro. It checks that it is not running as an account in
the Windows Administrators group, so the WSL distro is registered under the
intended limited Windows account. Ubuntu package installation may prompt for
the Linux user's `sudo` password.

Use `-CheckOnly` to validate the current account and WSL/Ubuntu prerequisites
without installing software. Use `-SkipModelDownload` to install Ollama without
downloading model weights, `-SkipOllama` to omit the local runtime, or
`-SkipOnboarding` to install OpenClaw without configuring a provider or Gateway
service. For example:

```powershell
.\install-openclaw-wsl.ps1 -SkipModelDownload
.\install-openclaw-wsl.ps1 -DistroName Ubuntu-22.04 -SkipOllama
```

The script keeps distro files and OpenClaw state in the WSL Linux filesystem;
it does not configure Windows-drive automount permissions. WSL's host-file
visibility and the Windows account's file permissions should be reviewed
separately. The default local model download is large and requires an internet
connection and sufficient WSL storage. After setup, the dashboard is available
at `http://localhost:18789` through WSL localhost forwarding.

## TODO

- [ ] Add GitHub Desktop to `dev-tools-install.ps1`.
- [ ] Add [Insomnia - The Collaborative API Development Platform](https://insomnia.rest/) to `dev-tools-install.ps1`.

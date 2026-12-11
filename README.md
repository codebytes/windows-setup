# Windows 11 Setup Scripts

[![Windows 11](https://img.shields.io/badge/Windows-11-0078D4?logo=windows11)](https://www.microsoft.com/windows/windows-11)
[![WinGet DSC](https://img.shields.io/badge/WinGet-DSC-blue)](https://learn.microsoft.com/en-us/windows/package-manager/configuration/)

Declarative Windows 11 machine setup using [WinGet DSC](https://learn.microsoft.com/en-us/windows/package-manager/configuration/) (Desired State Configuration). One command to go from a fresh Windows install to a fully configured dev machine.

Inspired by [Scott Hanselman's wingetdevsetup](https://github.com/shanselman/wingetdevsetup).

## Quick Start

### Remote — one command from a fresh machine

Open **PowerShell** and paste:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force; $script = Join-Path $env:TEMP 'windows-setup-boot.ps1'; irm 'https://raw.githubusercontent.com/codebytes/windows-setup/main/boot.ps1' | Set-Content -Path $script -Encoding UTF8; & $script
```

> The script self-elevates to Administrator — you'll see a UAC prompt if you're not already elevated.

### Local — from a cloned repo

```powershell
git clone https://github.com/codebytes/windows-setup.git
cd windows-setup
.\boot.ps1
```

## What Gets Installed

The DSC configuration (`codebytes.dev.dsc.yml`) sets up everything in one pass:

| Category | What's included |
|---|---|
| **Git & GitHub** | Git, GitHub CLI, GitHub Desktop |
| **Editors** | VS Code, Visual Studio Enterprise (with [.vsconfig](.vsconfig) workloads, including the C++ build tools Rust needs) |
| **Runtimes & SDKs** | .NET 8, .NET 9, .NET 10, .NET 11, Python 3.15, uv, Node.js, Go, Rust (rustup) |
| **Containers** | Podman, Podman Desktop |
| **Terminal & Shell** | Windows Terminal, PowerShell 7, Oh My Posh |
| **WSL** | WSL + Ubuntu 24.04 (then run [`wsl/setup-ubuntu.sh`](wsl/setup-ubuntu.sh) inside it) |
| **AI Tooling** | GitHub Copilot app, Claude, ChatGPT, Gemini apps; Claude Code, Codex, Gemini, Copilot and Hugging Face CLIs; WinApp CLI, Intelligent Terminal (experimental), AI Dev Gallery, Foundry Toolkit for VS Code |
| **AI / Local Models** | Foundry Local, Ollama, LM Studio, llama.cpp |
| **Dev Tools** | UniGetUI, LINQPad 8, Azure CLI, Azure Developer CLI, Aspire CLI, Bicep, kubectl, Helm, k9s, Terraform, jq, yq, Kusto Explorer |
| **Daily Apps** | Google Chrome, Mozilla Firefox, PowerToys |
| **Windows Settings** | Developer Mode, show file extensions, hide taskbar widgets |
| **Security** | PUA protection, disable autoplay/autorun/delivery optimization |
| **Personalization** | Dev Drive on D:, Oh My Posh theme, Fira Code (Windows Terminal default), Cascadia Code and Meslo Nerd Fonts, PowerShell profile |

## How It Works

```
boot.ps1                          ← you run this
  ├─ Self-elevates to Admin
  ├─ Installs / repairs WinGet
  ├─ Enables winget configure
  └─ Runs: winget configuration -f codebytes.dev.dsc.yml
                                    ↑
                        Declarative YAML that WinGet
                        processes resource-by-resource
```

**WinGet DSC** is a declarative configuration engine built into WinGet. You describe the desired state of your machine in YAML, and WinGet makes it so — installing packages, applying settings, and running scripts as needed. Resources that are already in the desired state are skipped automatically.

## After Setup

When the DSC run completes, `boot.ps1` prints these next steps:

```powershell
# 1. Authenticate with GitHub
gh auth login

# 2. Clone your repos to D:\github (or ~/source/repos if no Dev Drive)
.\clone-repos.ps1

# 3. Restart to finish WSL, Visual Studio, and other pending installs
Restart-Computer

# 4. Set up Ubuntu in WSL (see below)
wsl -d Ubuntu-24.04 -- bash -c "curl -fsSL https://raw.githubusercontent.com/codebytes/windows-setup/main/wsl/setup-ubuntu.sh | bash"
```

## WSL Ubuntu Setup

[`wsl/setup-ubuntu.sh`](wsl/setup-ubuntu.sh) sets up the Ubuntu distro for general and local AI development. It works on x64 and Arm64 and is safe to re-run.

| Category | What's included |
|---|---|
| **Base** | build-essential, cmake, ninja, git, git-lfs, ripgrep, fd, fzf, jq, tmux, systemd enabled |
| **Git & GitHub** | GitHub CLI, Git Credential Manager shared with Windows |
| **Runtimes & SDKs** | .NET 10 and 11 (in `~/.dotnet`), Node.js LTS (fnm), uv, Python 3.15 (via uv), Go, Rust (rustup) |
| **Cloud & Kubernetes** | Azure CLI, Azure Developer CLI, Aspire CLI, Bicep, kubectl, Helm, k9s, Terraform, yq |
| **Containers** | Podman, plus NVIDIA Container Toolkit and a CDI spec when a GPU is visible |
| **AI** | Claude Code, Codex, Gemini and Copilot CLIs, Hugging Face CLI, CUDA toolkit (when a GPU is visible) |
| **Shell** | Oh My Posh with the same `codebytes.omp.json` theme |

```bash
# From a clone, inside Ubuntu
./wsl/setup-ubuntu.sh               # everything (CUDA toolkit only if a GPU is visible)
./wsl/setup-ubuntu.sh --skip-cuda   # skip the CUDA toolkit
./wsl/setup-ubuntu.sh --skip-ai     # skip GPU containers, CUDA and AI tools
```

Notes:

- The GPU comes from the **Windows** NVIDIA driver. Never install an NVIDIA Linux driver inside WSL. Check with `nvidia-smi -L`.
- GPU containers with Podman: `podman run --rm --device nvidia.com/gpu=all ubuntu nvidia-smi -L`
- The CUDA toolkit is installed by default when a GPU is visible (skip it with `--skip-cuda`). On Arm64 it comes from NVIDIA's Ubuntu SBSA repo, since NVIDIA has no WSL-specific Arm64 repo yet. It's only needed to compile CUDA code; PyTorch wheels, Ollama and llama.cpp bring their own CUDA runtime.
- WSL 2.9.3+ includes `wslc` (WSL containers), so there is nothing extra to install for it.
- Ubuntu's own `python3` is left alone because system tools depend on it. Use `python3.15` or `uv venv --python 3.15`.
- If Windows programs on the PATH get picked up instead of Linux ones, you can stop WSL adding the Windows PATH. This is not set by the script:

  ```ini
  # /etc/wsl.conf (then run: wsl --shutdown)
  [interop]
  appendWindowsPath = false
  ```

## Windows on Arm (Surface Laptop Ultra / NVIDIA RTX Spark)

The same configuration runs on x64 and Arm64. WinGet picks the native Arm64 installer when one exists. These packages only have x64 installers and run under Prism emulation on Arm64:

- **LINQPad 8** (LINQPad 9 has an Arm64-capable build)
- **Azure CLI**, **Azure Developer CLI** and **Terraform** (all native Arm64 in the WSL setup)

Kusto Explorer installs through ClickOnce rather than WinGet and hasn't been tested on Arm64.

A few tools have no package in the WinGet community source, so the config installs them another way:

- **AI Dev Gallery** comes from the Microsoft Store (`source: msstore`, ID `9N9PN1MM3BD5`), so the Store must be available and signed in.
- **Foundry Toolkit for VS Code** (formerly AI Toolkit) is a VS Code extension, installed with `code --install-extension ms-windows-ai-studio.windows-ai-studio`.
- **Gemini CLI** installs from npm, and the **Hugging Face CLI** installs as a uv tool.

Visual Studio's WinGet installer is the x64 bootstrapper, but it installs native Arm64 Visual Studio.

GPU and memory tips for RTX Spark machines:

- The NVIDIA driver and **NVIDIA app** come from Windows Update or nvidia.com, not WinGet. Use the NVIDIA app to set how much of the unified memory is reserved for the GPU.
- WSL gets half of the system memory by default. To load large models in WSL, raise it in `%UserProfile%\.wslconfig`, then run `wsl --shutdown`:

  ```ini
  [wsl2]
  memory=96GB
  ```

## Repository Structure

```
├── boot.ps1                  # Bootstrapper: admin elevation → WinGet repair → DSC run
├── codebytes.dev.dsc.yml     # Declarative DSC config (packages, settings, scripts)
├── codebytes.omp.json        # Oh My Posh prompt theme
├── clone-repos.ps1           # Clone personal GitHub repos via gh CLI
├── wsl/
│   └── setup-ubuntu.sh       # WSL Ubuntu setup for dev and local AI (re-runnable)
├── .vsconfig                 # Visual Studio workload/component selection
└── README.md
```

## Customizing

### Add a package

1. Find the winget ID: `winget search "App Name"`
2. Add a block to `codebytes.dev.dsc.yml`:

```yaml
    - resource: Microsoft.WinGet.DSC/WinGetPackage
      id: myapp
      directives:
        description: Install My App
        allowPrerelease: true
      settings:
        id: Vendor.AppId
        source: winget
```

### Remove a package

Delete its resource block from `codebytes.dev.dsc.yml`.

### Change Visual Studio workloads

Edit [`.vsconfig`](.vsconfig) — the DSC configuration applies it after VS installs. You can export your current workloads from the VS Installer → More → Export configuration.

### Change the Oh My Posh theme

Edit [`codebytes.omp.json`](codebytes.omp.json). The DSC profile setup downloads it to `<Documents>/PowerShell/codebytes.omp.json` — a single shared theme used on every machine (synced via OneDrive/Known Folder Move) rather than a per-machine copy.

### Change which repos get cloned

Edit the `$repos` array in [`clone-repos.ps1`](clone-repos.ps1).

### Change bloatware removal list

Edit the package names in the `RemoveBloatware` script block inside `codebytes.dev.dsc.yml`. To list installed UWP apps:

```powershell
Get-AppxPackage | Select-Object Name | Sort-Object Name
```

## Requirements

| Requirement | Details |
|---|---|
| **OS** | Windows 11 |
| **PowerShell** | 5.1+ (built in) |
| **Admin** | Script self-elevates via UAC |
| **WinGet** | Installed/repaired automatically by `boot.ps1` |
| **Internet** | Required for package downloads and DSC config fetch |

## Dev Drive

The DSC configuration creates a 50 GB [Dev Drive](https://learn.microsoft.com/en-us/windows/dev-drive/) on **D:** using ReFS. This is a performance-optimized volume for developer workloads.

- The volume is labeled **Dev Drive** and mounted as **D:**; a scheduled task re-mounts it at startup
- If the VHDX already exists, re-running just mounts it again on D:
- If D: is already used by another drive, the step is skipped with a warning and nothing is changed
- `clone-repos.ps1` clones to `D:\github` when available, otherwise falls back to `~/source/repos`

## FAQ

**Can I re-run it safely?**
Yes. WinGet DSC is idempotent — already-installed packages and applied settings are skipped.

**What if I don't want everything?**
Fork the repo and remove resource blocks from `codebytes.dev.dsc.yml`. Each block is self-contained.

**What if WinGet isn't installed?**
`boot.ps1` handles this automatically using `Repair-WinGetPackageManager`, with a manual fallback that downloads the required dependencies.

**How long does it take?**
15–30 minutes on a fresh machine depending on internet speed. Re-runs are much faster since most packages get skipped.

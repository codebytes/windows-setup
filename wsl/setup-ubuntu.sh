#!/usr/bin/env bash
#
# codebytes WSL Ubuntu Setup
#
# Sets up an Ubuntu (24.04+) WSL distro for general and local AI development.
# Works on x64 and Arm64 (e.g. Surface Laptop Ultra with NVIDIA RTX Spark).
# Safe to re-run: every step checks whether it is already done.
#
# Usage (inside Ubuntu):
#   ./wsl/setup-ubuntu.sh               # everything (CUDA toolkit only if a GPU is visible)
#   ./wsl/setup-ubuntu.sh --skip-cuda   # skip the CUDA toolkit
#   ./wsl/setup-ubuntu.sh --skip-ai     # skip GPU containers, CUDA and AI tools
#
# From Windows:
#   wsl -d Ubuntu-24.04 -- bash -c "curl -fsSL https://raw.githubusercontent.com/codebytes/windows-setup/main/wsl/setup-ubuntu.sh | bash"
#
# Notes:
#   - Never install an NVIDIA Linux driver inside WSL. The Windows driver provides
#     the GPU to WSL (libcuda and nvidia-smi live in /usr/lib/wsl/lib).
#   - The CUDA toolkit is only needed to compile CUDA code. PyTorch wheels, Ollama,
#     llama.cpp releases and vLLM bring their own CUDA runtime.

set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/codebytes/windows-setup/main"
DOTNET_CHANNELS=("10.0" "11.0")
PYTHON_VERSION="3.15"
SKIP_CUDA=false
SKIP_AI=false

for arg in "$@"; do
  case "$arg" in
    --skip-cuda) SKIP_CUDA=true ;;
    --with-cuda) ;;  # old flag; CUDA is now installed by default
    --skip-ai)   SKIP_AI=true ;;
    -h|--help)   sed -n '2,24p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

# ── Helpers ────────────────────────────────────────────────────────────
c_cyan='\033[36m'; c_green='\033[32m'; c_yellow='\033[33m'; c_red='\033[31m'; c_off='\033[0m'
step() { echo -e "\n${c_cyan}==> $*${c_off}"; }
ok()   { echo -e "  ${c_green}$*${c_off}"; }
skip() { echo -e "  ${c_yellow}SKIP: $*${c_off}"; }
warn() { echo -e "  ${c_yellow}WARN: $*${c_off}"; }
has()  { command -v "$1" >/dev/null 2>&1; }

apt_install() {
  local missing=()
  for pkg in "$@"; do
    dpkg -s "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
  done
  if [ ${#missing[@]} -eq 0 ]; then
    skip "already installed: $*"
  else
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
  fi
}

# ── Preflight ──────────────────────────────────────────────────────────
if [ "$(id -u)" -eq 0 ]; then
  echo -e "${c_red}Run this as your normal user, not root. It uses sudo where needed.${c_off}" >&2
  exit 1
fi
if ! grep -qi microsoft /proc/version 2>/dev/null; then
  warn "This does not look like WSL. Continuing anyway."
fi
. /etc/os-release
if [ "${ID:-}" != "ubuntu" ]; then
  echo -e "${c_red}This script supports Ubuntu only (found: ${ID:-unknown}).${c_off}" >&2
  exit 1
fi

ARCH="$(uname -m)"   # x86_64 or aarch64
echo ""
echo -e "${c_cyan}========================================${c_off}"
echo -e "${c_cyan}  codebytes WSL Ubuntu Setup${c_off}"
echo -e "${c_cyan}  Ubuntu ${VERSION_ID} on ${ARCH}${c_off}"
echo -e "${c_cyan}========================================${c_off}"

sudo -v
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

# ── WSL config: systemd ────────────────────────────────────────────────
step "Checking /etc/wsl.conf (systemd)"
if grep -qs '^\s*systemd\s*=\s*true' /etc/wsl.conf; then
  skip "systemd already enabled"
else
  if grep -qs '^\s*systemd\s*=' /etc/wsl.conf; then
    sudo sed -i 's/^\s*systemd\s*=.*/systemd=true/' /etc/wsl.conf
  elif grep -qs '^\[boot\]' /etc/wsl.conf; then
    sudo sed -i '/^\[boot\]/a systemd=true' /etc/wsl.conf
  else
    printf '\n[boot]\nsystemd=true\n' | sudo tee -a /etc/wsl.conf >/dev/null
  fi
  ok "Enabled systemd. Run 'wsl --shutdown' from Windows afterwards to apply it."
fi

# ── Base packages ──────────────────────────────────────────────────────
step "Updating apt and installing base packages"
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
apt_install \
  build-essential cmake ninja-build pkg-config \
  ca-certificates curl wget gnupg lsb-release apt-transport-https \
  git git-lfs unzip zip jq ripgrep fd-find fzf tree htop tmux \
  python3 python3-venv python3-pip libicu-dev

# ── Git: use the Windows Git Credential Manager ────────────────────────
step "Configuring Git credential helper"
gcm=""
for candidate in \
  "/mnt/c/Program Files/Git/mingw64/bin/git-credential-manager.exe" \
  "/mnt/c/Program Files/Git/clangarm64/bin/git-credential-manager.exe" \
  "/mnt/c/Program Files/Git/mingw64/libexec/git-core/git-credential-manager.exe"; do
  if [ -f "$candidate" ]; then gcm="$candidate"; break; fi
done
if [ -n "$gcm" ]; then
  git config --global credential.helper "$gcm"
  ok "Using $gcm"
else
  skip "Git for Windows Credential Manager not found; leaving credential.helper unchanged"
fi
git lfs install --skip-repo >/dev/null

# ── GitHub CLI ─────────────────────────────────────────────────────────
step "Installing GitHub CLI"
if has gh; then
  skip "gh $(gh --version | head -1 | awk '{print $3}')"
else
  sudo mkdir -p -m 755 /etc/apt/keyrings
  wget -qO- https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  sudo apt-get update
  apt_install gh
fi

# ── .NET SDKs ──────────────────────────────────────────────────────────
step "Installing .NET SDKs (${DOTNET_CHANNELS[*]})"
export DOTNET_ROOT="$HOME/.dotnet"
dotnet_install="$(mktemp)"
curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$dotnet_install"
for channel in "${DOTNET_CHANNELS[@]}"; do
  if [ -x "$DOTNET_ROOT/dotnet" ] && "$DOTNET_ROOT/dotnet" --list-sdks | grep -q "^${channel%.0}\."; then
    skip ".NET $channel SDK"
  else
    bash "$dotnet_install" --channel "$channel" --install-dir "$DOTNET_ROOT" --no-path
  fi
done
rm -f "$dotnet_install"
export PATH="$DOTNET_ROOT:$HOME/.dotnet/tools:$PATH"

# ── Node.js (fnm) ──────────────────────────────────────────────────────
step "Installing Node.js LTS via fnm"
FNM_DIR="$HOME/.local/share/fnm"
if [ ! -x "$FNM_DIR/fnm" ]; then
  curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$FNM_DIR" --skip-shell
else
  skip "fnm already installed"
fi
export PATH="$FNM_DIR:$PATH"
eval "$(fnm env --shell bash)"
fnm install --lts
fnm default lts-latest

# ── uv (Python) ────────────────────────────────────────────────────────
step "Installing uv"
if has uv; then
  uv self update || true
else
  curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh
fi

# Newest Python via uv (adds python3.15 to ~/.local/bin). Ubuntu's own python3
# is left alone because system tools depend on it.
step "Installing Python ${PYTHON_VERSION} via uv"
uv python install "$PYTHON_VERSION"

# ── Go (official release) ──────────────────────────────────────────────
step "Installing Go"
case "$ARCH" in
  x86_64)  go_arch="amd64" ;;
  aarch64) go_arch="arm64" ;;
  *) echo "Unsupported architecture for Go: $ARCH" >&2; exit 1 ;;
esac
go_latest="$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1)"
go_current="$( [ -x /usr/local/go/bin/go ] && /usr/local/go/bin/go env GOVERSION || true )"
if [ "$go_current" = "$go_latest" ]; then
  skip "$go_latest"
else
  go_tgz="$(mktemp --suffix=.tar.gz)"
  curl -fsSL "https://go.dev/dl/${go_latest}.linux-${go_arch}.tar.gz" -o "$go_tgz"
  sudo rm -rf /usr/local/go
  sudo tar -C /usr/local -xzf "$go_tgz"
  rm -f "$go_tgz"
  ok "Installed $go_latest"
fi
export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"

# ── Rust (rustup) ──────────────────────────────────────────────────────
step "Installing Rust via rustup"
if [ -x "$HOME/.cargo/bin/rustup" ]; then
  "$HOME/.cargo/bin/rustup" update stable
else
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
fi
export PATH="$HOME/.cargo/bin:$PATH"

# ── Azure CLI ──────────────────────────────────────────────────────────
step "Installing Azure CLI"
if has az; then
  skip "az already installed"
else
  curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
fi

# ── Azure Developer CLI ────────────────────────────────────────────────
step "Installing Azure Developer CLI (azd)"
if has azd; then
  skip "azd already installed"
else
  curl -fsSL https://aka.ms/install-azd.sh | bash
fi

# ── Aspire CLI ─────────────────────────────────────────────────────────
step "Installing Aspire CLI"
if has aspire || [ -x "$HOME/.aspire/bin/aspire" ]; then
  skip "aspire already installed"
else
  curl -sSL https://aspire.dev/install.sh | bash
fi

# ── Podman ─────────────────────────────────────────────────────────────
step "Installing Podman"
apt_install podman uidmap slirp4netns

# ── Cloud and Kubernetes CLIs ──────────────────────────────────────────
case "$ARCH" in
  x86_64)  k_arch="amd64"; bicep_arch="x64" ;;
  aarch64) k_arch="arm64"; bicep_arch="arm64" ;;
  *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

step "Installing kubectl"
kube_latest="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
if has kubectl && [ "$(kubectl version --client -o json 2>/dev/null | jq -r .clientVersion.gitVersion)" = "$kube_latest" ]; then
  skip "kubectl $kube_latest"
else
  curl -fsSLo "$HOME/.local/bin/kubectl" "https://dl.k8s.io/release/${kube_latest}/bin/linux/${k_arch}/kubectl"
  chmod +x "$HOME/.local/bin/kubectl"
fi

step "Installing Helm"
if has helm; then
  skip "helm $(helm version --short 2>/dev/null)"
else
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash
fi

step "Installing k9s"
if has k9s; then
  skip "k9s already installed"
else
  k9s_deb="$(mktemp --suffix=.deb)"
  curl -fsSL "https://github.com/derailed/k9s/releases/latest/download/k9s_linux_${k_arch}.deb" -o "$k9s_deb"
  sudo apt-get install -y "$k9s_deb"
  rm -f "$k9s_deb"
fi

step "Installing Terraform"
if ! dpkg -s terraform >/dev/null 2>&1; then
  wget -qO- https://apt.releases.hashicorp.com/gpg \
    | sudo gpg --dearmor --yes -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
    | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
  sudo apt-get update
fi
apt_install terraform

# Ubuntu's yq package is a different tool, so use the mikefarah/yq release
step "Installing yq and Bicep CLI"
curl -fsSLo "$HOME/.local/bin/yq" "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${k_arch}"
chmod +x "$HOME/.local/bin/yq"
curl -fsSLo "$HOME/.local/bin/bicep" "https://github.com/Azure/bicep/releases/latest/download/bicep-linux-${bicep_arch}"
chmod +x "$HOME/.local/bin/bicep"

# ── Oh My Posh (same theme as Windows) ─────────────────────────────────
step "Installing Oh My Posh"
if has oh-my-posh; then
  oh-my-posh upgrade --force >/dev/null 2>&1 || skip "oh-my-posh already installed"
else
  curl -fsSL https://ohmyposh.dev/install.sh | bash -s -- -d "$HOME/.local/bin"
fi
mkdir -p "$HOME/.config/oh-my-posh"
script_dir=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$script_dir" ] && [ -f "$script_dir/../codebytes.omp.json" ]; then
  cp "$script_dir/../codebytes.omp.json" "$HOME/.config/oh-my-posh/codebytes.omp.json"
else
  curl -fsSL "$REPO_RAW/codebytes.omp.json" -o "$HOME/.config/oh-my-posh/codebytes.omp.json"
fi

# ── GPU and AI tooling ─────────────────────────────────────────────────
GPU_OK=false
if [ "$SKIP_AI" = false ]; then
  step "Checking GPU access from WSL"
  export PATH="$PATH:/usr/lib/wsl/lib"
  if has nvidia-smi && nvidia-smi -L >/dev/null 2>&1; then
    GPU_OK=true
    nvidia-smi -L | sed 's/^/  /'
  else
    warn "No NVIDIA GPU visible. Update the Windows NVIDIA driver (Windows Update or the NVIDIA app), then run 'wsl --shutdown'."
  fi

  if [ "$GPU_OK" = true ]; then
    step "Installing NVIDIA Container Toolkit (GPU containers with Podman via CDI)"
    if ! dpkg -s nvidia-container-toolkit >/dev/null 2>&1; then
      curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
        | sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
      curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
        | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
        | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null
      sudo apt-get update
    fi
    apt_install nvidia-container-toolkit
    # Regenerate the CDI spec every run so it tracks Windows driver updates.
    sudo mkdir -p /etc/cdi
    sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml >/dev/null
    ok "CDI spec written. Test: podman run --rm --device nvidia.com/gpu=all ubuntu nvidia-smi -L"
  fi

  if [ "$SKIP_CUDA" = true ]; then
    skip "CUDA toolkit (--skip-cuda)"
  elif [ "$GPU_OK" != true ]; then
    skip "CUDA toolkit (no NVIDIA GPU visible)"
  else
    step "Installing CUDA toolkit (no driver)"
    if [ -x /usr/local/cuda/bin/nvcc ]; then
      skip "$(/usr/local/cuda/bin/nvcc --version | tail -1)"
    else
      case "$ARCH" in
        x86_64)  cuda_repo="wsl-ubuntu/x86_64" ;;
        # NVIDIA has no WSL-specific Arm64 repo yet; the Ubuntu SBSA repo is used and
        # only the toolkit meta-package is installed (never cuda, cuda-drivers).
        aarch64) cuda_repo="ubuntu${VERSION_ID//./}/sbsa" ;;
        *) echo "Unsupported architecture for CUDA: $ARCH" >&2; exit 1 ;;
      esac
      # A CUDA failure shouldn't stop the rest of the setup
      keyring="$(mktemp --suffix=.deb)"
      if curl -fsSL "https://developer.download.nvidia.com/compute/cuda/repos/${cuda_repo}/cuda-keyring_1.1-1_all.deb" -o "$keyring" \
        && sudo dpkg -i "$keyring" \
        && sudo apt-get update \
        && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y cuda-toolkit-13; then
        ok "CUDA toolkit installed in /usr/local/cuda"
      else
        warn "CUDA toolkit install failed. Re-run later, or use --skip-cuda."
      fi
      rm -f "$keyring"
    fi
  fi

  step "Installing AI coding CLIs (Claude Code, Codex, Gemini, Copilot)"
  if has claude; then
    skip "Claude Code already installed (it updates itself)"
  else
    curl -fsSL https://claude.ai/install.sh | bash
  fi
  # npm globals live under the active fnm Node version
  for pkg in @openai/codex @google/gemini-cli @github/copilot; do
    if npm ls -g --depth=0 "$pkg" >/dev/null 2>&1; then
      npm update -g "$pkg"
    else
      npm install -g "$pkg"
    fi
  done

  step "Installing AI command-line tools"
  if has hf; then
    skip "Hugging Face CLI already installed"
  else
    uv tool install "huggingface_hub[cli]"
  fi
fi

# ── Shell profile ──────────────────────────────────────────────────────
step "Updating ~/.bashrc"
begin_marker="# >>> windows-setup >>>"
end_marker="# <<< windows-setup <<<"
block=$(cat <<'BLOCK'
# >>> windows-setup >>>
# Managed by codebytes/windows-setup (wsl/setup-ubuntu.sh). Re-running the script rewrites this block.
export PATH="$HOME/.local/bin:$PATH"
export DOTNET_ROOT="$HOME/.dotnet"
export PATH="$DOTNET_ROOT:$HOME/.dotnet/tools:$PATH"
[ -d "$HOME/.aspire/bin" ] && export PATH="$HOME/.aspire/bin:$PATH"
[ -d /usr/local/go/bin ] && export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"
[ -d "$HOME/.cargo/bin" ] && export PATH="$HOME/.cargo/bin:$PATH"
[ -d /usr/local/cuda/bin ] && export PATH="/usr/local/cuda/bin:$PATH"
if [ -x "$HOME/.local/share/fnm/fnm" ]; then
  export PATH="$HOME/.local/share/fnm:$PATH"
  eval "$(fnm env --use-on-cd --shell bash)"
fi
if command -v oh-my-posh >/dev/null 2>&1 && [ -f "$HOME/.config/oh-my-posh/codebytes.omp.json" ]; then
  eval "$(oh-my-posh init bash --config "$HOME/.config/oh-my-posh/codebytes.omp.json")"
fi
alias fd=fdfind
# <<< windows-setup <<<
BLOCK
)
touch "$HOME/.bashrc"
if grep -qF "$begin_marker" "$HOME/.bashrc"; then
  tmp="$(mktemp)"
  awk -v b="$begin_marker" -v e="$end_marker" '
    $0==b {skip=1; next}
    $0==e {skip=0; next}
    !skip {print}
  ' "$HOME/.bashrc" > "$tmp"
  cat "$tmp" > "$HOME/.bashrc"
  rm -f "$tmp"
fi
printf '\n%s\n' "$block" >> "$HOME/.bashrc"
ok "Profile block written"

# ── Summary ────────────────────────────────────────────────────────────
step "Summary"
show() { if has "$1"; then printf '  %-12s %s\n' "$1" "$("$@" 2>/dev/null | head -1)"; else printf '  %-12s %s\n' "$1" "not on PATH yet (open a new shell)"; fi; }
show git --version
show gh --version
show dotnet --version
show node --version
show uv --version
show go version
show rustc --version
show "python${PYTHON_VERSION}" --version
show az version --query '"azure-cli"' -o tsv
show azd version
show podman --version
show kubectl version --client
show helm version --short
show terraform version
show yq --version
show bicep --version
show hf version
show claude --version
show codex --version
show gemini --version
show copilot --version
[ -x "$HOME/.aspire/bin/aspire" ] && printf '  %-12s %s\n' aspire "$("$HOME/.aspire/bin/aspire" --version 2>/dev/null | head -1)"
[ -x /usr/local/cuda/bin/nvcc ] && printf '  %-12s %s\n' nvcc "$(/usr/local/cuda/bin/nvcc --version | tail -1)"
if [ "$GPU_OK" = true ]; then
  printf '  %-12s %s\n' gpu "$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader | head -1)"
fi

echo ""
echo -e "${c_cyan}========================================${c_off}"
echo -e "${c_cyan}  NEXT STEPS:${c_off}"
echo -e "${c_cyan}========================================${c_off}"
echo -e "${c_yellow}  1. Open a new shell (or run: source ~/.bashrc)${c_off}"
echo -e "${c_yellow}  2. Sign in: gh auth login, az login, azd auth login${c_off}"
echo -e "${c_yellow}  3. Per project: uv venv --python ${PYTHON_VERSION} && uv pip install torch${c_off}"
echo -e "${c_cyan}========================================${c_off}"

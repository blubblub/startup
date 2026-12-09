#!/usr/bin/env bash
set -e

# Configuration (can be overridden via environment variables)
REPO_URL="${REPO_URL:-}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/project}"
BRANCH="${BRANCH:-main}"
NODE_VERSION="${NODE_VERSION:-24}"

# Pinned installer scripts (immutable commit URLs + sha256 of that blob).
# Homebrew/install install.sh @ d17e74230425aaad45f4c5da9c7d563744cb9b80 (2026-12-02)
HOMEBREW_INSTALL_URL="https://raw.githubusercontent.com/Homebrew/install/d17e74230425aaad45f4c5da9c7d563744cb9b80/install.sh"
HOMEBREW_INSTALL_SHA256="1a3e980f037257256f665a6dd3a67091d6f760e62459ea73c1bbd2e454c6530b"
# docker/docker-install install.sh @ 6937af6a110f3e5935f3116242eb079505cd56f0 (2026-11-06)
DOCKER_INSTALL_URL="https://raw.githubusercontent.com/docker/docker-install/6937af6a110f3e5935f3116242eb079505cd56f0/install.sh"
DOCKER_INSTALL_SHA256="77f623a9f23857ebc45a50e37696fc406e3a60bda4ef17399444f792ecf8895d"
# ohmyzsh/ohmyzsh tools/install.sh @ f5d571c66d43c47e4e3b47df2fcd0b07c20f0c5a (2026-11-09)
OHMYZSH_INSTALL_URL="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/f5d571c66d43c47e4e3b47df2fcd0b07c20f0c5a/tools/install.sh"
OHMYZSH_INSTALL_SHA256="3f9f1b6269deddc51cdcab2a689f54821e6e62c24401f970de4bfafad328b2ef"
# nvm-sh/nvm v0.40.8 @ a885b885fef16fac4bc544188fb25e9e37ae83e8
# v0.40.5 fixed CVE-2026-10796; stay on the 0.40 line (not 0.41).
NVM_INSTALL_URL="https://raw.githubusercontent.com/nvm-sh/nvm/a885b885fef16fac4bc544188fb25e9e37ae83e8/install.sh"
NVM_INSTALL_SHA256="48a0eee9a60e07422dce0eb5774754c83889570ca1ee2566c516acbe8af03a9e"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Download url to dest and require the sha256 of a pinned blob. Fails closed.
download_verified() {
    local url="$1"
    local sha256="$2"
    local dest="$3"

    curl -fsSL "$url" -o "$dest" || return 1

    if command_exists sha256sum; then
        echo "${sha256}  ${dest}" | sha256sum -c - || return 1
    elif command_exists shasum; then
        echo "${sha256}  ${dest}" | shasum -a 256 -c - || return 1
    else
        log_error "sha256sum or shasum is required to verify downloads"
        return 1
    fi
}

# Download a pinned script, verify it, run it, then delete it.
run_verified_script() {
    local url="$1"
    local sha256="$2"
    local interpreter="$3"
    local dest status=0

    dest="$(mktemp)"
    if ! download_verified "$url" "$sha256" "$dest"; then
        rm -f "$dest"
        return 1
    fi

    "$interpreter" "$dest" || status=$?
    rm -f "$dest"
    return "$status"
}

detect_os() {
    local os
    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    case "$os" in
        darwin*) echo "darwin" ;;
        linux*)  echo "linux" ;;
        *)       echo "unknown" ;;
    esac
}

detect_package_manager() {
    if command_exists apt-get; then
        echo "apt"
    elif command_exists dnf; then
        echo "dnf"
    elif command_exists yum; then
        echo "yum"
    elif command_exists pacman; then
        echo "pacman"
    elif command_exists zypper; then
        echo "zypper"
    elif command_exists apk; then
        echo "apk"
    elif command_exists brew; then
        echo "brew"
    else
        echo "unknown"
    fi
}

install_xcode_clt() {
    log_info "Installing Xcode Command Line Tools..."
    
    # Check if already installed
    if xcode-select -p &>/dev/null; then
        log_info "Xcode Command Line Tools already installed"
        return 0
    fi
    
    # Headless installation via softwareupdate
    touch /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    
    local clt_package
    clt_package=$(softwareupdate -l 2>/dev/null | grep -o '.*Command Line Tools.*' | head -n 1 | sed 's/^[* ]*//' | tr -d '\n')
    
    if [ -n "$clt_package" ]; then
        log_info "Installing: $clt_package"
        softwareupdate -i "$clt_package" --verbose
    else
        log_warn "Could not find Command Line Tools package via softwareupdate"
        log_info "Falling back to xcode-select --install (may require GUI interaction)"
        xcode-select --install 2>/dev/null || true
        log_warn "Please complete the installation in the GUI dialog, then re-run this script"
        exit 1
    fi
    
    rm -f /tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    log_success "Xcode Command Line Tools installed"
}

ensure_homebrew_in_path() {
    # Ensure Homebrew is in PATH (needed for non-interactive shells)
    if [ -d "/opt/homebrew/bin" ] && [[ ":$PATH:" != *":/opt/homebrew/bin:"* ]]; then
        export PATH="/opt/homebrew/bin:$PATH"
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -d "/usr/local/bin" ] && [[ ":$PATH:" != *":/usr/local/bin:"* ]]; then
        export PATH="/usr/local/bin:$PATH"
    fi
}

install_homebrew() {
    # First ensure any existing Homebrew is in PATH
    ensure_homebrew_in_path
    
    if command_exists brew; then
        log_info "Homebrew already installed"
        return 0
    fi
    
    log_info "Installing Homebrew..."
    NONINTERACTIVE=1 run_verified_script \
        "$HOMEBREW_INSTALL_URL" \
        "$HOMEBREW_INSTALL_SHA256" \
        /bin/bash || return 1
    
    # Add Homebrew to PATH for Apple Silicon Macs
    if [ -d "/opt/homebrew/bin" ]; then
        export PATH="/opt/homebrew/bin:$PATH"
        echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> "$HOME/.zprofile"
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -d "/usr/local/bin" ]; then
        export PATH="/usr/local/bin:$PATH"
    fi
    
    log_success "Homebrew installed"
}

install_git_linux() {
    local pkg_manager="$1"
    log_info "Installing git via $pkg_manager..."
    
    case "$pkg_manager" in
        apt)
            sudo apt-get update -y
            sudo apt-get install -y git
            ;;
        dnf)
            sudo dnf install -y git
            ;;
        yum)
            sudo yum install -y git
            ;;
        pacman)
            sudo pacman -Sy --noconfirm git
            ;;
        zypper)
            sudo zypper install -y git
            ;;
        apk)
            sudo apk add --no-cache git
            ;;
        *)
            log_error "Unknown package manager: $pkg_manager"
            return 1
            ;;
    esac
    
    log_success "Git installed"
}

install_git_macos() {
    log_info "Installing git on macOS..."
    
    # First ensure Xcode CLT is installed (includes git)
    install_xcode_clt
    
    # Verify git is available
    if command_exists git; then
        log_success "Git is available"
        return 0
    fi
    
    # Fallback: install via Homebrew
    install_homebrew
    brew install git
    log_success "Git installed via Homebrew"
}

ensure_git() {
    if command_exists git; then
        log_info "Git already installed: $(git --version)"
        return 0
    fi
    
    local os
    os=$(detect_os)
    
    if [ "$os" = "darwin" ]; then
        install_git_macos
    elif [ "$os" = "linux" ]; then
        local pkg_manager
        pkg_manager=$(detect_package_manager)
        install_git_linux "$pkg_manager"
    else
        log_error "Unsupported operating system: $os"
        return 1
    fi
}

install_chrome_macos() {
    if [ -d "/Applications/Google Chrome.app" ]; then
        log_info "Google Chrome already installed"
    else
        log_info "Installing Google Chrome..."
        brew install --cask google-chrome
        
        # Remove quarantine attribute
        if [ -d "/Applications/Google Chrome.app" ]; then
            xattr -r -d com.apple.quarantine "/Applications/Google Chrome.app" 2>/dev/null || true
        fi
        
        log_success "Google Chrome installed"
    fi
    
    # Set Chrome as default browser
    local current_browser
    current_browser=$(defaults read ~/Library/Preferences/com.apple.LaunchServices/com.apple.launchservices.secure LSHandlers 2>/dev/null | grep -A2 'LSHandlerURLScheme = https' | grep LSHandlerRoleAll | awk -F'"' '{print $2}' || echo "")
    
    if [ "$current_browser" = "com.google.chrome" ]; then
        log_info "Chrome is already the default browser"
    else
        log_info "Setting Chrome as default browser..."
        open -a "Google Chrome" --args --make-default-browser
        log_success "Chrome set as default browser"
    fi
}

install_chrome_linux() {
    if command_exists google-chrome || command_exists google-chrome-stable; then
        log_info "Google Chrome already installed"
        return 0
    fi
    
    log_info "Installing Google Chrome..."
    
    local pkg_manager
    pkg_manager=$(detect_package_manager)
    
    case "$pkg_manager" in
        apt)
            local deb
            deb="$(mktemp)"
            mv "$deb" "${deb}.deb"
            deb="${deb}.deb"
            curl -fsSL https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb -o "$deb"
            sudo apt-get install -y "$deb"
            rm -f "$deb"
            ;;
        dnf|yum)
            sudo $pkg_manager install -y https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm
            ;;
        *)
            log_warn "Cannot install Chrome automatically on this distribution"
            return 1
            ;;
    esac
    
    log_success "Google Chrome installed"
}

install_warp_macos() {
    if [ -d "/Applications/Warp.app" ]; then
        log_info "Warp already installed"
        return 0
    fi
    
    log_info "Installing Warp..."
    brew install --cask warp
    
    # Remove quarantine attribute
    if [ -d "/Applications/Warp.app" ]; then
        xattr -r -d com.apple.quarantine "/Applications/Warp.app" 2>/dev/null || true
    fi
    
    log_success "Warp installed"
}

install_warp_linux() {
    if command_exists warp-terminal; then
        log_info "Warp already installed"
        return 0
    fi
    
    log_info "Installing Warp..."
    
    local pkg_manager
    pkg_manager=$(detect_package_manager)
    
    case "$pkg_manager" in
        apt)
            curl -fsSL https://releases.warp.dev/linux/keys/warp.asc | sudo gpg --dearmor -o /usr/share/keyrings/warp.gpg
            echo "deb [arch=amd64 signed-by=/usr/share/keyrings/warp.gpg] https://releases.warp.dev/linux/deb stable main" | sudo tee /etc/apt/sources.list.d/warp.list
            sudo apt-get update
            sudo apt-get install -y warp-terminal
            ;;
        dnf|yum)
            sudo rpm --import https://releases.warp.dev/linux/keys/warp.asc
            echo -e "[warp]\nname=Warp Terminal\nbaseurl=https://releases.warp.dev/linux/rpm/stable\nenabled=1\ngpgcheck=1\ngpgkey=https://releases.warp.dev/linux/keys/warp.asc" | sudo tee /etc/yum.repos.d/warp.repo
            sudo $pkg_manager install -y warp-terminal
            ;;
        *)
            log_warn "Cannot install Warp automatically on this distribution"
            return 1
            ;;
    esac
    
    log_success "Warp installed"
}

install_oh_my_zsh() {
    if [ -d "$HOME/.oh-my-zsh" ]; then
        log_info "Oh My Zsh already installed"
    else
        log_info "Installing Oh My Zsh..."
        # BRANCH is this script's repo checkout, not Oh My Zsh's branch.
        RUNZSH=no CHSH=no BRANCH=master run_verified_script \
            "$OHMYZSH_INSTALL_URL" \
            "$OHMYZSH_INSTALL_SHA256" \
            sh || return 1
        log_success "Oh My Zsh installed"
    fi
    
    # Set steeef theme
    if [ -f "$HOME/.zshrc" ]; then
        local current_theme
        current_theme=$(grep '^ZSH_THEME=' "$HOME/.zshrc" | cut -d'"' -f2)
        
        if [ "$current_theme" = "steeef" ]; then
            log_info "Oh My Zsh theme already set to steeef"
        else
            log_info "Setting Oh My Zsh theme to steeef..."
            sed -i'' -e 's/^ZSH_THEME=.*/ZSH_THEME="steeef"/' "$HOME/.zshrc"
            log_success "Oh My Zsh theme set to steeef"
        fi
        
        # Add locale exports if not present
        if ! grep -q 'export LANG=en_US.UTF-8' "$HOME/.zshrc"; then
            log_info "Adding locale exports to .zshrc..."
            echo '' >> "$HOME/.zshrc"
            echo '# Locale settings' >> "$HOME/.zshrc"
            echo 'export LANG=en_US.UTF-8' >> "$HOME/.zshrc"
            echo 'export LC_ALL="en_US.UTF-8"' >> "$HOME/.zshrc"
            log_success "Locale exports added to .zshrc"
        else
            log_info "Locale exports already present in .zshrc"
        fi
    fi
}

install_nvm() {
    export NVM_DIR="$HOME/.nvm"
    
    if [ -s "$NVM_DIR/nvm.sh" ]; then
        log_info "nvm already installed"
        source "$NVM_DIR/nvm.sh"
        return 0
    fi
    
    log_info "Installing nvm..."
    run_verified_script \
        "$NVM_INSTALL_URL" \
        "$NVM_INSTALL_SHA256" \
        bash || return 1
    
    # Load nvm
    source "$NVM_DIR/nvm.sh"
    
    log_success "nvm installed"
}

install_node() {
    # Ensure nvm is loaded
    export NVM_DIR="$HOME/.nvm"
    source "$NVM_DIR/nvm.sh"
    
    # Check if the desired Node version is already installed and set as default
    if nvm ls "$NODE_VERSION" &>/dev/null && [ "$(nvm current)" = "v$NODE_VERSION" ] 2>/dev/null; then
        log_info "Node.js $NODE_VERSION already installed and active"
        return 0
    fi
    
    log_info "Installing Node.js $NODE_VERSION..."
    nvm install "$NODE_VERSION"
    nvm use "$NODE_VERSION"
    nvm alias default "$NODE_VERSION"
    
    log_success "Node.js $(node --version) installed"
}

configure_dock_macos() {
    log_info "Configuring Dock..."
    
    # Clear all apps from dock
    defaults write com.apple.dock persistent-apps -array
    
    # Add Chrome
    if [ -d "/Applications/Google Chrome.app" ]; then
        defaults write com.apple.dock persistent-apps -array-add \
            "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>/Applications/Google Chrome.app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    fi
    
    # Add Warp
    if [ -d "/Applications/Warp.app" ]; then
        defaults write com.apple.dock persistent-apps -array-add \
            "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>/Applications/Warp.app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    fi
    
    # Add System Settings (macOS Ventura+) or System Preferences
    if [ -d "/System/Applications/System Settings.app" ]; then
        defaults write com.apple.dock persistent-apps -array-add \
            "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>/System/Applications/System Settings.app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    elif [ -d "/Applications/System Preferences.app" ]; then
        defaults write com.apple.dock persistent-apps -array-add \
            "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>/Applications/System Preferences.app</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    fi
    
    # Disable recent applications in dock
    defaults write com.apple.dock show-recents -bool false
    
    # Restart dock to apply changes
    killall Dock
    
    log_success "Dock configured"
}

install_rosetta() {
    # Only needed on Apple Silicon Macs
    if [ "$(uname -m)" != "arm64" ]; then
        return 0
    fi
    
    # Check if Rosetta is already installed
    if /usr/bin/pgrep -q oahd; then
        log_info "Rosetta already installed"
        return 0
    fi
    
    log_info "Installing Rosetta 2..."
    softwareupdate --install-rosetta --agree-to-license
    log_success "Rosetta 2 installed"
}

install_docker_linux() {
    if command_exists docker; then
        log_info "Docker already installed: $(docker --version)"
        return 0
    fi
    
    log_info "Installing Docker on Linux..."

    local dest status=0
    dest="$(mktemp)"
    if ! download_verified "$DOCKER_INSTALL_URL" "$DOCKER_INSTALL_SHA256" "$dest"; then
        rm -f "$dest"
        return 1
    fi
    sudo sh "$dest" || status=$?
    rm -f "$dest"
    if [ "$status" -ne 0 ]; then
        return "$status"
    fi
    
    # Add current user to docker group
    if [ -n "$SUDO_USER" ]; then
        sudo usermod -aG docker "$SUDO_USER"
        log_info "Added $SUDO_USER to docker group"
    elif [ -n "$USER" ] && [ "$USER" != "root" ]; then
        sudo usermod -aG docker "$USER"
        log_info "Added $USER to docker group"
    fi
    
    # Start and enable docker service
    if command_exists systemctl; then
        sudo systemctl start docker 2>/dev/null || true
        sudo systemctl enable docker 2>/dev/null || true
    fi
    
    log_success "Docker installed"
    log_warn "You may need to log out and back in for docker group changes to take effect"
}

install_docker_macos() {
    if [ -d "/Applications/Docker.app" ]; then
        log_info "Docker Desktop already installed"
    else
        log_info "Installing Docker Desktop on macOS..."
        brew install --cask docker
        
        # Remove quarantine attribute for headless operation
        if [ -d "/Applications/Docker.app" ]; then
            xattr -r -d com.apple.quarantine /Applications/Docker.app 2>/dev/null || true
        fi
        
        log_success "Docker Desktop installed"
    fi
    
    # Start Docker Desktop
    log_info "Starting Docker Desktop..."
    open -a Docker
    
    # Wait for Docker to be ready
    log_info "Waiting for Docker to start..."
    local max_attempts=30
    local attempt=0
    while ! docker info &>/dev/null; do
        attempt=$((attempt + 1))
        if [ $attempt -ge $max_attempts ]; then
            log_warn "Docker took too long to start. It may still be initializing."
            return 0
        fi
        sleep 2
    done
    
    log_success "Docker is running"
}

prompt_repo_url() {
    if [ -z "$REPO_URL" ]; then
        echo ""
        read -p "Enter repository URL (or press Enter to skip): " REPO_URL
        if [ -z "$REPO_URL" ]; then
            log_info "No repository URL provided, skipping clone"
        fi
    fi
}

clone_repository() {
    if [ -z "$REPO_URL" ]; then
        return 0
    fi
    
    log_info "Cloning repository: $REPO_URL"
    
    if [ -d "$INSTALL_DIR" ]; then
        log_warn "Directory $INSTALL_DIR already exists"
        if [ -d "$INSTALL_DIR/.git" ]; then
            log_info "Pulling latest changes..."
            cd "$INSTALL_DIR"
            git fetch origin
            git checkout "$BRANCH"
            git pull origin "$BRANCH"
            return 0
        else
            log_error "Directory exists but is not a git repository"
            return 1
        fi
    fi
    
    git clone --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
    log_success "Repository cloned to $INSTALL_DIR"
}

run_install_script() {
    if [ -z "$REPO_URL" ]; then
        return 0
    fi
    
    local install_script="$INSTALL_DIR/scripts/install.sh"
    
    if [ -f "$install_script" ]; then
        log_info "Running install script: $install_script"
        chmod +x "$install_script"
        cd "$INSTALL_DIR"
        "$install_script"
        log_success "Install script completed"
    else
        log_info "No install script found at $install_script"
    fi
}

main() {
    echo ""
    echo "=========================================="
    echo "  Startup Bootstrap Script"
    echo "=========================================="
    echo ""
    
    local os
    os=$(detect_os)
    log_info "Detected OS: $os"
    
    if [ "$os" = "unknown" ]; then
        log_error "Unsupported operating system"
        exit 1
    fi
    
    if [ "$os" = "darwin" ]; then
        # macOS setup
        install_xcode_clt
        install_homebrew
        ensure_git
        install_chrome_macos
        install_warp_macos
        install_oh_my_zsh
        install_nvm
        install_node
        install_rosetta
        install_docker_macos
        configure_dock_macos
    elif [ "$os" = "linux" ]; then
        # Linux setup
        local pkg_manager
        pkg_manager=$(detect_package_manager)
        log_info "Detected package manager: $pkg_manager"
        ensure_git
        install_chrome_linux
        install_warp_linux
        install_nvm
        install_node
        install_docker_linux
    fi
    
    # Prompt for repository URL if not provided
    prompt_repo_url
    
    # Clone repository
    clone_repository
    
    # Run install script if exists
    run_install_script
    
    echo ""
    log_success "Bootstrap completed!"
    echo ""
}

main "$@"

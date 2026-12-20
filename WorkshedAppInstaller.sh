#!/bin/bash
# Pop!_OS / Ubuntu Fresh Install Setup Script – 2026 Edition
# Author: workshed (@mdleslie) 
# Version: 1.0.16 Hades edition (Pop!_OS 26.04 LTS ready) (Bring it on memorable edit.)
# Updated: 2026-12-08
# co-authored by Grok

set -eEuo pipefail
IFS=$'\n\t'

# Initialize completed status flag
script_completed="false"

##############################
# Configuration & Variables
##############################

if [[ $EUID -eq 0 ]]; then
    echo "ERROR: Run this script as your regular user (without sudo). The script will prompt for sudo when needed."
    exit 1
fi

TARGET_USER="$USER"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]] && { echo "ERROR: Cannot find home for $TARGET_USER"; exit 1; }

# shellcheck disable=SC1091
. /etc/os-release
OS_VERSION_ID="${VERSION_ID:-}"
OS_CODENAME="${VERSION_CODENAME:-${UBUNTU_CODENAME:-}}"

log_file="$TARGET_HOME/install_log.txt"
update_summary="$TARGET_HOME/install_summary.txt"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
installed_deb_packages=()
installed_flatpak_apps=()
installed_snap_packages=()
installed_desktop_apps=()
failed_deb_packages=()
failed_flatpak_apps=()
failed_snap_packages=()
failed_desktop_apps=()

##############################
# EDIT THESE THREE ARRAYS 
##############################

deb_packages=(
    fortune-mod
    cowsay
    ubuntu-restricted-extras
    fuse3
    build-essential
    pkg-config
    mesa-utils
    ffmpeg
    mpv
    mediainfo
    vlc
    fastfetch
    libssl-dev
    libexpat1-dev
    libgl1-mesa-dev
    libgstreamer1.0-dev
    libgstreamer-plugins-base1.0-dev
    gstreamer1.0-plugins-bad
    gstreamer1.0-plugins-ugly
    gstreamer1.0-plugins-good
    gstreamer1.0-libav
    libavcodec-extra
    nfs-common
    cifs-utils
    cpu-x
    python3
    figlet
    fonts-inter
    ncdu
    pydf
    ffmpegthumbnailer
    bind9-dnsutils
    inetutils-traceroute
    whois
    nmap
    btop
    cmake
    libcairo2-dev
    libx11-dev
    lv2-dev
    nasm
    rar
    unrar
    p7zip-full
    p7zip-rar
    tree
    wget
    curl
    gnupg
    ca-certificates
    libsndfile1-dev
    libxcursor-dev
    libxext-dev
    libxrandr-dev
    net-tools
    ethtool
    boxes
    yubikey-manager
    fido2-tools
    smartmontools
    bacula-console-qt
    exiftool
    mediainfo-gui
    speedtest-cli
    git
    gh
    # Gaming packages
    #steam-installer
    #steam-devices
    #gamemode
    #mangohud
    #gamescope
    #vulkan-tools
    #mesa-vulkan-drivers
    #libvulkan1:i386
)

# Pop!_OS / Ubuntu 26.04 (resolute) renamed the non-free RAR codec package.
# Keep the array entry above for older releases; rewrite it here for 26.04+.
if [[ "$OS_VERSION_ID" == "26.04" || "$OS_CODENAME" == "resolute" ]]; then
    for i in "${!deb_packages[@]}"; do
        if [[ "${deb_packages[$i]}" == "p7zip-rar" ]]; then
            deb_packages[$i]="7zip-rar"
        fi
    done
fi

flatpak_apps=(
    com.synology.SynologyDrive
    com.brave.Browser
    org.kde.kdenlive
    fr.handbrake.ghb
    com.obsproject.Studio
    org.telegram.desktop
    com.bitwarden.desktop
    org.localsend.localsend_app
    io.github.shiftey.Desktop
    com.github.tchx84.Flatseal
    org.gnome.Shotwell
    com.google.Chrome
    io.github.flattool.Warehouse
    com.discordapp.Discord
    org.inkscape.Inkscape
    it.mijorus.gearlever
    eu.betterbird.Betterbird
    tv.plex.PlexDesktop
    io.github.cosmic_utils.camera
    com.yubico.yubioath
    dev.edfloreshz.CosmicTweaks
    org.upscayl.Upscayl
    # Gaming packages
    #net.lutris.Lutris
    #net.davidotek.pupgui2
)

snap_packages=(
    spotify
    ticker
)

##############################
# Core Functions 
##############################

log() {
    local lvl="$1" msg="$2"
    printf "[%s] [%s] %s\n" "$(date +'%Y-%m-%d %H:%M:%S')" "$lvl" "$msg" | tee -a "$log_file"
    logger -p "user.${lvl,,}" "$msg"
}

display() {
    echo -e "${1}${2}${NC}" >> "$log_file"
    if command -v lolcat >/dev/null 2>&1 && [[ -t 1 ]]; then
        echo -e "$2" | lolcat
    else
        echo -e "$2"
    fi
}

banner() {
    local line='########################################'
    for _ in 1 2 3; do
        if command -v lolcat >/dev/null 2>&1 && [[ -t 1 ]]; then
            echo "$line" | lolcat
        else
            echo "$line"
        fi
    done
}

cache_sudo() {
    (while :; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done) 2>/dev/null &
    SUDO_KEEPALIVE_PID=$!
}

cleanup() {
    log INFO "Running cleanup..."
    [ -n "${SUDO_KEEPALIVE_PID:-}" ] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    if [[ "$script_completed" != "true" ]] && [[ -f "$TARGET_HOME/.bashrc.bak" ]]; then
        mv "$TARGET_HOME/.bashrc.bak" "$TARGET_HOME/.bashrc"
        log WARNING ".bashrc reverted due to incomplete setup"
    fi
}

# Attach EXIT trap so cleanup triggers automatically if script fails or exits
trap cleanup EXIT

# Validate sudo upfront before starting
sudo -v || { echo "ERROR: Sudo authentication failed."; exit 1; }
cache_sudo

# lolcat check/installation
if ! command -v lolcat &>/dev/null; then
    log INFO "Installing lolcat – aesthetics matter, po!"
    sudo apt update && sudo apt install -y lolcat
fi

display $GREEN "Lets go, it's showtime!"
banner
sleep 4s

##############################
# System update + Nala
##############################
log INFO "Enabling i386 architecture, updating system + installing Nala"
display $GREEN "Enabling 32-bit support, updating, and upgrading..."
sudo dpkg --add-architecture i386
sudo apt update && sudo apt upgrade -y
sudo apt install -y nala

display $BLUE "Breaking new gate."
banner
sleep 4s

##############################
# Microsoft Fonts + DVD support
##############################
log INFO "Preconfiguring Microsoft fonts and libdvd-pkg"
display $GREEN "Installing Microsoft fonts and libdvd – safe mode, po!"

# 1. PURGE
sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y libdvd-pkg ttf-mscorefonts-installer 2>/dev/null || true

# 2. PRE-SEED
sudo debconf-set-selections <<EOF
ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true
libdvd-pkg libdvd-pkg/build boolean true
libdvd-pkg libdvd-pkg/post-invoke_hook-install boolean true
libdvd-pkg libdvd-pkg/first-install note
libdvd-pkg libdvd-pkg/upgrade note
EOF

# 3. INSTALL
sudo DEBIAN_FRONTEND=noninteractive apt-get install -yq ttf-mscorefonts-installer libdvd-pkg

# 4. BUILD & CONFIGURE
sudo DEBIAN_FRONTEND=noninteractive dpkg-reconfigure -f noninteractive libdvd-pkg

display $GREEN "Microsoft fonts + DVD playback installed perfectly – po!"
echo '########################################' | lolcat 2>/dev/null || echo '########################################'
sleep 3s
display $GREEN "Are you a fan of delicious flavor?"
sleep 2s

# Install deb packages — try one nala batch first (faster); on failure, fall back
# to per-package installs so a single missing name can't wipe the whole list.
log INFO "Preparing ${#deb_packages[@]} deb packages"
to_install=()
for package in "${deb_packages[@]}"; do
    if dpkg -l 2>/dev/null | grep -q "^ii  ${package%%:*}"; then
        log INFO "$package → already installed"
    else
        to_install+=("$package")
    fi
done

if [[ ${#to_install[@]} -eq 0 ]]; then
    log INFO "All deb packages already installed — nothing to do"
else
    log INFO "Batch-installing ${#to_install[@]} deb packages"
    display $GREEN "Installing ${#to_install[@]} deb packages in one batch..."
    if sudo nala install -y "${to_install[@]}"; then
        installed_deb_packages+=("${to_install[@]}")
        log INFO "Batch deb install completed successfully"
        display $GREEN "Batch deb install OK — po!"
    else
        log WARNING "Batch deb install failed — falling back to per-package install"
        display $YELLOW "Batch failed — installing remaining packages one at a time..."
        for package in "${to_install[@]}"; do
            if dpkg -l 2>/dev/null | grep -q "^ii  ${package%%:*}"; then
                # Installed before the batch aborted mid-transaction
                installed_deb_packages+=("$package")
                log INFO "$package → already present after partial batch"
            else
                log INFO "Installing $package"
                if sudo nala install -y "$package"; then
                    installed_deb_packages+=("$package")
                else
                    failed_deb_packages+=("$package")
                    log ERROR "Failed to install $package (continuing)"
                    display $RED "Failed to install $package — continuing"
                fi
            fi
        done
    fi
fi

# Flatpak setup
log INFO "Installing ${#flatpak_apps[@]} Flatpak apps (System-Wide)"
display $GREEN "Installing Flatpak applications..."

# 1. Ensure Flatpak is installed
if ! command -v flatpak &>/dev/null; then
    log INFO "Flatpak not installed, installing now..."
    sudo nala install -y flatpak
fi

# 2. Remove conflicting 'user' remote so the system one takes priority
flatpak remote-delete --user flathub 2>/dev/null || true

# 3. Add Remote (System-Wide) & refresh AppStream data
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
sudo flatpak update --appstream || true

# 4. Install Loop
for app in "${flatpak_apps[@]}"; do
    if flatpak list | grep -q "$app"; then
        log INFO "$app → already installed"
    else
        log INFO "Installing Flatpak → $app"
        if sudo flatpak install --system -y --noninteractive flathub "$app" >> "$log_file" 2>&1; then
            installed_flatpak_apps+=("$app")
            log INFO "$app installed successfully"
        else
            failed_flatpak_apps+=("$app")
            log ERROR "Failed to install $app"
            display $RED "Failed to install $app"
        fi
    fi
done

##############################
# Snap Setup 
##############################
log INFO "Installing Snapd and ${#snap_packages[@]} Snap packages"
display $GREEN "Setting up Snap environment..."

# 1. Install snapd service
if ! command -v snap &>/dev/null; then
    log INFO "snapd not found installed already. Installing snapd..."
    sudo nala install -y snapd
fi

# 2. Start and enable the service immediately and wait for seeding
sudo systemctl enable --now snapd.socket
sudo snap wait system seed.loaded

# 3. Install the core snap and snapd
log INFO "Installing Snapd..."
sudo snap install snapd

log INFO "Installing Snap Core..."
sudo snap install core

# 4. Install Snap Loop
for snap_app in "${snap_packages[@]}"; do
    if snap list | grep -q "$snap_app"; then
        log INFO "$snap_app → already installed"
    else
        log INFO "Installing Snap → $snap_app"
        if sudo snap install "$snap_app"; then
            installed_snap_packages+=("$snap_app") 
            log INFO "$snap_app installed successfully"
        else
            failed_snap_packages+=("$snap_app")
            log ERROR "Failed to install $snap_app"
            display $RED "Failed to install $snap_app"
        fi
    fi
done

display $GREEN "I am losing my mind."
banner
sleep 3s

##############################
# Cursor + Grok Bot (apt)
##############################
log INFO "Installing Cursor and Grok Bot from the official apt repositories"
display $GREEN "Installing Cursor and Grok Bot – signed apt repos, po!"

sudo mkdir -p /usr/share/keyrings

# Shared Anysphere signing key (Cursor uses anysphere.gpg; Grok Bot expects grok-bot.gpg)
if [[ ! -f /usr/share/keyrings/anysphere.gpg ]]; then
    curl -fsSL https://downloads.cursor.com/keys/anysphere.asc \
        | gpg --dearmor \
        | sudo tee /usr/share/keyrings/anysphere.gpg > /dev/null
fi
if [[ ! -f /usr/share/keyrings/grok-bot.gpg ]]; then
    sudo cp /usr/share/keyrings/anysphere.gpg /usr/share/keyrings/grok-bot.gpg
fi

# Cursor apt source (DEB822) — matches what the official .deb writes
if [[ ! -f /etc/apt/sources.list.d/cursor.sources ]]; then
    sudo tee /etc/apt/sources.list.d/cursor.sources > /dev/null <<'EOF'
### THIS FILE IS AUTOMATICALLY CONFIGURED ###
# You may comment out this entry, but any other modifications may be lost.
Types: deb
URIs: https://downloads.cursor.com/aptrepo
Suites: stable
Components: main
Architectures: amd64,arm64
Signed-By: /usr/share/keyrings/anysphere.gpg
EOF
fi

# Grok Bot apt source (DEB822) — separate suite on the same host
if [[ ! -f /etc/apt/sources.list.d/grok-bot.sources ]]; then
    sudo tee /etc/apt/sources.list.d/grok-bot.sources > /dev/null <<'EOF'
### THIS FILE IS AUTOMATICALLY CONFIGURED ###
# grok-bot rewrites this file on every install and upgrade.
# To disable the source, set Enabled: no below; that setting is kept.
Types: deb
URIs: https://downloads.cursor.com/aptrepo
Suites: grok-bot
Components: main
Signed-By: /usr/share/keyrings/grok-bot.gpg
EOF
fi

sudo nala update || sudo apt update

for desktop_app in cursor grok-bot; do
    if dpkg -l 2>/dev/null | grep -q "^ii  ${desktop_app} "; then
        log INFO "$desktop_app → already installed"
    else
        log INFO "Installing $desktop_app"
        if sudo nala install -y "$desktop_app"; then
            installed_desktop_apps+=("$desktop_app")
            log INFO "$desktop_app installed successfully"
        else
            failed_desktop_apps+=("$desktop_app")
            log ERROR "Failed to install $desktop_app"
            display $RED "Failed to install $desktop_app"
        fi
    fi
done

display $GREEN "Cursor + Grok Bot ready — sign in after first launch."
banner
sleep 2s

# ---------------------------------------------------------
# CONFIGURE LOG ROTATION
# ---------------------------------------------------------

display $GREEN "Configuring log rotation for Arkive logs..."

LOG_DIR="$TARGET_HOME/logs"

# Ensure the log directory exists with correct permissions
mkdir -p "$LOG_DIR"
chown "$TARGET_USER:$TARGET_USER" "$LOG_DIR"

# Create the logrotate config file
cat << EOF | sudo tee /etc/logrotate.d/arkive_files > /dev/null
${log_file} {
    su $TARGET_USER $TARGET_USER
    daily
    rotate 4
    size 5M
    missingok
    notifempty
    compress
}
EOF

display $GREEN "Log rotation configured."

##############################
#  FINAL TOUCHES 
##############################

# Custom update script 
log INFO "Downloading your custom update.sh script"
display $GREEN "Creating and downloading the update.sh script."
sudo curl -fsSL https://raw.githubusercontent.com/mdleslie/workshed/workshed/update.sh \
    -o /usr/bin/update.sh
sudo chmod +x /usr/bin/update.sh
display $GREEN "update.sh installed → just run 'update' anytime!"
sleep 2s

# Custom file archiving 
log INFO "Downloading your custom arkive_files.sh script"
display $GREEN "Creating and downloading the arkive_files.sh script."
sudo curl -fsSL https://raw.githubusercontent.com/mdleslie/workshed/workshed/arkive_files.sh \
    -o /usr/bin/arkive_files.sh
sudo chmod +x /usr/bin/arkive_files.sh
display $GREEN "arkive_files.sh installed → just run 'store' anytime!"
sleep 2s

# Bash aliases (idempotent — skip if already loaded)
log INFO "Adding Workshed bash aliases"
display $GREEN "Modifying .bashrc file to include useful aliases."
WORKSHED_BASHRC_MARKER="# ── Workshed aliases loaded – po! ──"
if grep -Fq "$WORKSHED_BASHRC_MARKER" "$TARGET_HOME/.bashrc" 2>/dev/null \
    || grep -Fq "WORKSHED BASH CONFIGURATION" "$TARGET_HOME/.bashrc" 2>/dev/null; then
    log INFO "Workshed aliases already present in .bashrc — skipping"
    display $YELLOW "Aliases already loaded — skipping append"
else
    cp "$TARGET_HOME/.bashrc" "$TARGET_HOME/.bashrc.bak" 2>/dev/null || true
    curl -fsSL https://raw.githubusercontent.com/mdleslie/workshed/workshed/bash.rc%20aliases \
        >> "$TARGET_HOME/.bashrc"
    echo -e "\n${WORKSHED_BASHRC_MARKER}" >> "$TARGET_HOME/.bashrc"
    display $GREEN "Aliases added! Open a new terminal or run 'source ~/.bashrc'"
fi
sleep 2s

# Mount folders for Unraid Server
log INFO "Adding folders to /mnt"
display $BLUE "Adding folders to /mnt."
sudo mkdir -p /mnt/data
sudo mkdir -p /mnt/repo

# NFS mounts for Arkive (idempotent — skip if mounts already registered)
log INFO "Adding NFS mounts to /etc/fstab"
display $BLUE "Modifying fstab file to include NFS mount to Arkive."
sudo mkdir -p /mnt/Arkive

if grep -Eq '(^|[[:space:]])(/mnt/Arkive|/mnt/data|/mnt/repo)([[:space:]]|$)' /etc/fstab \
    || grep -Fq '192.168.1.150:/volume1/Arkive_Share' /etc/fstab \
    || grep -Fq '192.168.1.233:/mnt/user/data' /etc/fstab; then
    log INFO "Workshed NFS mounts already present in /etc/fstab — skipping"
    display $YELLOW "NFS mounts already in fstab — skipping append"
else
    sudo cp /etc/fstab /etc/fstab.bak
    curl -fsSL https://raw.githubusercontent.com/mdleslie/workshed/workshed/fstab \
        | sudo tee -a /etc/fstab > /dev/null
    display $GREEN "NFS mounts added – they’ll appear after reboot"
fi
sleep 2s

# Band Maid fastfetch logo 
log INFO "Downloading an impossibly hard rocking maid logo, po."
display $GREEN "Adding new logo for fastfetch. An impossibly hard rocking maid logo, po."
sleep 3s
mkdir -p "$TARGET_HOME/.local/share/fastfetch/logos"
curl -fsSL https://raw.githubusercontent.com/mdleslie/workshed/workshed/maid \
    -o "$TARGET_HOME/.local/share/fastfetch/logos/maid"

display $GREEN "Band Maid logo installed – po!"
sleep 2s

##############################
# Ticker Configuration (Snap Mode)
##############################
log INFO "Configuring Ticker watchlist for $TARGET_USER"
display $GREEN "Setting up Ticker watchlist... tracking the gains, po!"

TICKER_SNAP_DIR="$TARGET_HOME/snap/ticker/common"
mkdir -p "$TICKER_SNAP_DIR"
chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/snap"

TICKER_CONFIG_URL="https://raw.githubusercontent.com/mdleslie/workshed/workshed/ticker.yaml"

if curl -fsSL "$TICKER_CONFIG_URL" -o "$TICKER_SNAP_DIR/ticker.yaml"; then
    log INFO "Ticker config downloaded to Snap directory"
    
    ln -sf "$TICKER_SNAP_DIR/ticker.yaml" "$TARGET_HOME/.ticker.yaml"
    chown -h "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.ticker.yaml"

    sudo snap connect ticker:home || true
    log INFO "Ticker Snap connected to home interface"
else
    log ERROR "Failed to download ticker.yaml from GitHub"
    display $RED "Could not grab the ticker config, po!"
fi

# yt-dlp & Bun setup
log INFO "Installing Bun JS runtime and yt-dlp via pipx"
display $GREEN "Installing Bun and yt-dlp"

# 1. Install Bun (The faster JS engine yt-dlp needs)
curl -fsSL https://bun.sh/install | bash

# 2. Ensure pipx is installed
if ! command -v pipx &>/dev/null; then
    sudo nala install -y pipx
fi

# 3. Setup paths and install yt-dlp
export PATH="$TARGET_HOME/.local/bin:$PATH"
pipx ensurepath --force >/dev/null 2>&1 || true
pipx install yt-dlp >/dev/null 2>&1 || pipx upgrade yt-dlp >/dev/null 2>&1

# 4. INJECT the YouTube challenge solvers (Crucial!)
pipx inject yt-dlp yt-dlp-ejs >/dev/null 2>&1 || true

display $GREEN "yt-dlp, Bun, and EJS solvers are now fully configured!"
sleep 2s

##############################
# Install summary
##############################
{
    echo "Workshed install summary — $(date +'%Y-%m-%d %H:%M:%S')"
    echo "Host: $(hostname) | Pop/Ubuntu ${OS_VERSION_ID:-unknown} (${OS_CODENAME:-unknown})"
    echo

    echo "=== Newly installed (this run) ==="
    echo "Deb (${#installed_deb_packages[@]}): ${installed_deb_packages[*]:-none}"
    echo "Flatpak (${#installed_flatpak_apps[@]}): ${installed_flatpak_apps[*]:-none}"
    echo "Snap (${#installed_snap_packages[@]}): ${installed_snap_packages[*]:-none}"
    echo "Desktop apt (${#installed_desktop_apps[@]}): ${installed_desktop_apps[*]:-none}"
    echo

    echo "=== Failed ==="
    fail_total=$((${#failed_deb_packages[@]} + ${#failed_flatpak_apps[@]} + ${#failed_snap_packages[@]} + ${#failed_desktop_apps[@]}))
    if [[ "$fail_total" -eq 0 ]]; then
        echo "none"
    else
        [[ ${#failed_deb_packages[@]} -gt 0 ]] && echo "Deb: ${failed_deb_packages[*]}"
        [[ ${#failed_flatpak_apps[@]} -gt 0 ]] && echo "Flatpak: ${failed_flatpak_apps[*]}"
        [[ ${#failed_snap_packages[@]} -gt 0 ]] && echo "Snap: ${failed_snap_packages[*]}"
        [[ ${#failed_desktop_apps[@]} -gt 0 ]] && echo "Desktop apt: ${failed_desktop_apps[*]}"
    fi
    echo

    echo "=== Next steps ==="
    echo "- reboot (NFS mounts / some drivers)"
    echo "- source ~/.bashrc  (or open a new terminal)"
    echo "- sign in: Cursor, Grok Bot, Bitwarden, Synology Drive, Discord, Steam as needed"
    echo "- gh auth login   (GitHub CLI — optional)"
    echo "- full log: $log_file"
} | tee "$update_summary"

fail_total=$((${#failed_deb_packages[@]} + ${#failed_flatpak_apps[@]} + ${#failed_snap_packages[@]} + ${#failed_desktop_apps[@]}))
if [[ "$fail_total" -gt 0 ]]; then
    display $YELLOW "Some installs failed — see $update_summary"
else
    display $GREEN "Install summary written → $update_summary"
fi

display $BLUE "Shop smart. Shop S-Mart."
banner
sleep 3s

script_completed="true"

exit 0
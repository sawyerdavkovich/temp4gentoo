
#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
# Gentoo KDE Plasma 6 - IN-PLACE INSTALLER
# Existing Gentoo amd64 + OpenRC installation
#
# DOES NOT:
#   - Partition or format disks
#   - Install Stage 3
#   - Replace the kernel
#   - Modify GRUB or /etc/fstab
#   - Replace make.conf
#   - Force unstable package keywords
#   - Change the Gentoo profile
# ============================================================

bail() {
    echo "ERROR: $*" >&2
    exit 1
}

confirm() {
    local answer
    read -r -p "$1 [y/N]: " answer
    [[ "${answer,,}" == "y" ]]
}

[[ $EUID -eq 0 ]] || bail "Run this script as root."

command -v emerge >/dev/null || bail "Portage/emerge not found."
command -v rc-update >/dev/null || bail "OpenRC not found."
command -v eselect >/dev/null || bail "eselect not found."

echo
echo "============================================"
echo "     GENTOO KDE PLASMA INSTALLER"
echo "============================================"
echo
echo "This installer modifies your EXISTING system."
echo "It will not reinstall Gentoo or touch partitions."
echo

# Architecture check
ARCH=$(portageq envvar ARCH 2>/dev/null || echo unknown)
[[ "$ARCH" == "amd64" ]] || bail "Expected amd64, found $ARCH."

# Init system check
if [[ -d /run/systemd/system ]]; then
    bail "This script is for OpenRC, not systemd."
fi

# Network check
echo "Checking network connectivity..."

if ! getent hosts distfiles.gentoo.org >/dev/null 2>&1; then
    bail "DNS/network unavailable. Fix networking before installing KDE."
fi

echo "Network check passed."

# Show existing profile
echo
echo "Current Gentoo profile:"
eselect profile show || true

echo
echo "Current Portage configuration:"
echo "VIDEO_CARDS: $(portageq envvar VIDEO_CARDS)"
echo "USE: $(portageq envvar USE)"
echo

echo "IMPORTANT:"
echo "This installer will NOT change your profile or USE flags."
echo "Make sure your graphics drivers and desktop profile are appropriate."
echo

# KDE applications selection
echo "KDE Plasma: full desktop environment"
echo "KDE Gear: additional collection of KDE applications"
echo

if confirm "Install the COMPLETE KDE Gear application collection too?"; then
    INSTALL_GEAR=true
else
    INSTALL_GEAR=false
fi

echo
echo "Packages selected:"
echo "  - kde-plasma/plasma-meta"
echo "  - gui-libs/display-manager-init"
echo "  - net-misc/networkmanager"
echo "  - media-video/pipewire"
echo "  - media-video/wireplumber"

if [[ "$INSTALL_GEAR" == true ]]; then
    echo "  - kde-apps/kde-apps-meta"
fi

echo

confirm "Proceed with the KDE installation?" || bail "Cancelled."

# Backup existing display manager configuration
BACKUP_DIR="/root/kde-install-backup-$(date +%Y%m%d-%H%M%S)"

mkdir -p "$BACKUP_DIR"

for file in \
    /etc/conf.d/display-manager \
    /etc/portage/make.conf \
    /etc/portage/package.use \
    /etc/portage/package.accept_keywords
do
    if [[ -e "$file" ]]; then
        cp -a "$file" "$BACKUP_DIR/"
    fi
done

echo
echo "Configuration backup: $BACKUP_DIR"

# Build package list
PACKAGES=(
    kde-plasma/plasma-meta
    gui-libs/display-manager-init
    net-misc/networkmanager
    media-video/pipewire
    media-video/wireplumber
)

if [[ "$INSTALL_GEAR" == true ]]; then
    PACKAGES+=(kde-apps/kde-apps-meta)
fi

# Preview dependency resolution
echo
echo "============================================"
echo "       PREVIEWING PACKAGE INSTALLATION"
echo "============================================"

emerge --pretend --verbose --update --deep --newuse \
    "${PACKAGES[@]}"

echo
confirm "Does the dependency plan look correct? Start installation?" ||
    bail "Cancelled. No packages installed."

# Actual installation
echo
echo "============================================"
echo "       INSTALLING KDE"
echo "============================================"

emerge --ask --verbose --update --deep --newuse \
    "${PACKAGES[@]}"

echo
echo "KDE packages installed successfully."

# Configure D-Bus
echo
echo "Configuring D-Bus..."

if [[ -f /etc/init.d/dbus ]]; then
    rc-update add dbus default
else
    echo "WARNING: D-Bus OpenRC service not found."
fi

# Configure NetworkManager
echo
echo "Configuring NetworkManager..."

if [[ -f /etc/init.d/NetworkManager ]]; then
    rc-update add NetworkManager default
else
    echo "WARNING: NetworkManager OpenRC service not found."
fi

# Configure display manager
echo
echo "Configuring SDDM..."

if [[ ! -f /etc/init.d/display-manager ]]; then
    bail "display-manager-init did not provide its OpenRC service."
fi

mkdir -p /etc/conf.d

if [[ -f /etc/conf.d/display-manager ]]; then
    cp -a /etc/conf.d/display-manager \
        "$BACKUP_DIR/display-manager.before-kde"
fi

if grep -q '^DISPLAYMANAGER=' /etc/conf.d/display-manager 2>/dev/null; then
    sed -i 's/^DISPLAYMANAGER=.*/DISPLAYMANAGER="sddm"/' \
        /etc/conf.d/display-manager
else
    echo 'DISPLAYMANAGER="sddm"' >> /etc/conf.d/display-manager
fi

rc-update add display-manager default

# Check elogind
if [[ -f /etc/init.d/elogind ]]; then
    rc-update add elogind boot
fi

# Final checks
echo
echo "============================================"
echo "       INSTALLATION FINISHED"
echo "============================================"

echo
echo "Installed KDE packages:"
qlist -I kde-plasma 2>/dev/null || true

echo
echo "Enabled OpenRC services:"
rc-update show default

echo
echo "Backup directory:"
echo "$BACKUP_DIR"

echo
echo "NEXT STEPS:"
echo "1. Check your graphics driver configuration."
echo "2. Check that D-Bus and elogind are configured."
echo "3. Check /etc/conf.d/display-manager."
echo "4. Reboot when everything is ready."
echo
echo "Run:"
echo "    reboot"
echo
echo "Select Plasma (Wayland) in SDDM."
echo
echo "============================================"

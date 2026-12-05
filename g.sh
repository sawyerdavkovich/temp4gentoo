
#!/usr/bin/env bash
set -Eeuo pipefail

# Gentoo KDE full installation - existing system only
# Supports amd64, OpenRC or systemd.
# Never partitions disks, formats filesystems, or replaces kernels.

die() { echo "ERROR: $*" >&2; exit 1; }
trap 'echo "INSTALLATION FAILED at line $LINENO. Check the output above." >&2' ERR

[[ $EUID -eq 0 ]] || die "Run with: sudo bash gentookde.sh"

for cmd in emerge eselect portageq tar date; do
    command -v "$cmd" >/dev/null || die "Missing command: $cmd"
done

ARCH=$(portageq envvar ARCH)
[[ "$ARCH" == amd64 ]] || die "This script expects amd64."

PID1=$(ps -p 1 -o comm= | xargs)
case "$PID1" in
    systemd) INIT=systemd ;;
    openrc-init|init) INIT=openrc ;;
    *) die "Unrecognized init system: $PID1" ;;
esac

echo "======================================"
echo "       GENTOO KDE FULL INSTALLER"
echo "======================================"
echo "Architecture: $ARCH"
echo "Init system: $INIT"
echo
echo "This is an in-place installation."
echo "No disk formatting or partitioning."
echo "No kernel or bootloader replacement."
echo

# Check network
getent hosts distfiles.gentoo.org >/dev/null ||
    die "Network/DNS unavailable. Fix networking first."

# Backup
BACKUP="/root/gentoo-pre-kde-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"

echo "Creating configuration backup: $BACKUP"

for item in portage conf.d fstab hostname locale.conf \
            resolv.conf make.conf
do
    if [[ -e "/etc/$item" || -L "/etc/$item" ]]; then
        cp -a "/etc/$item" "$BACKUP/"
    fi
done

# Record current profile
eselect profile show | tee "$BACKUP/profile-before.txt"

# Sync repositories
echo
echo "Synchronizing Gentoo repositories..."
emerge --sync

# Find matching Plasma profile
echo
echo "Finding matching Plasma profile..."

PROFILE_LIST=$(eselect profile list)

if [[ "$INIT" == systemd ]]; then
    PROFILE_LINE=$(printf '%s\n' "$PROFILE_LIST" |
        grep -E '/desktop/plasma/systemd([[:space:]]|$)' |
        head -n1 || true)
else
    PROFILE_LINE=$(printf '%s\n' "$PROFILE_LIST" |
        grep -E '/desktop/plasma([[:space:]]|$)' |
        grep -v '/systemd' |
        head -n1 || true)
fi

[[ -n "$PROFILE_LINE" ]] ||
    die "Matching Plasma profile not found. Inspect eselect profile list."

PROFILE_NUMBER=$(echo "$PROFILE_LINE" |
    sed -E 's/^[[:space:]]*\[([0-9]+)\].*/\1/')

echo "Selected profile:"
echo "$PROFILE_LINE"

# Confirm before modifying the profile
echo
echo "The installer will:"
echo "  1. Switch to the Plasma desktop profile"
echo "  2. Rebuild affected @world packages"
echo "  3. Install complete KDE Plasma"
echo "  4. Install KDE Gear applications"
echo "  5. Install PipeWire and WirePlumber"
echo "  6. Install NetworkManager"
echo "  7. Configure login and system services"
echo
echo "Configuration backup: $BACKUP"

read -r -p "Type INSTALL to proceed: " ANSWER
[[ "$ANSWER" == INSTALL ]] || die "Cancelled."

# Profile switch
echo
echo "Switching Gentoo profile..."

eselect profile set "$PROFILE_NUMBER"

eselect profile show | tee "$BACKUP/profile-after.txt"

# Rebuild world against new profile
echo
echo "Rebuilding @world for new profile..."

emerge --verbose --update --deep --newuse \
    --with-bdeps=y --ask=n @world

# Install KDE and supporting applications
echo
echo "Installing KDE Plasma and KDE Gear..."

emerge --verbose --ask=n \
    kde-plasma/plasma-meta \
    kde-apps/kde-apps-meta \
    net-misc/networkmanager \
    media-video/pipewire \
    media-video/wireplumber

# Install OpenRC/systemd appropriate services
if [[ "$INIT" == openrc ]]; then
    echo
    echo "Configuring OpenRC..."

    for service in dbus elogind NetworkManager display-manager; do
        if [[ -f "/etc/init.d/$service" ]]; then
            case "$service" in
                elogind) rc-update add "$service" boot ;;
                *) rc-update add "$service" default ;;
            esac
        else
            echo "NOTICE: $service init script not found."
        fi
    done

    # Configure SDDM if display-manager-init is available
    if [[ -f /etc/conf.d/display-manager ]]; then
        cp -a /etc/conf.d/display-manager \
            "$BACKUP/display-manager-before"

        if grep -q '^DISPLAYMANAGER=' /etc/conf.d/display-manager; then
            sed -i 's/^DISPLAYMANAGER=.*/DISPLAYMANAGER="sddm"/' \
                /etc/conf.d/display-manager
        else
            echo 'DISPLAYMANAGER="sddm"' \
                >> /etc/conf.d/display-manager
        fi
    fi

else
    echo
    echo "Configuring systemd..."

    systemctl enable NetworkManager
    systemctl enable sddm
    systemctl enable dbus
    systemctl enable elogind 2>/dev/null || true
fi

# Environment
echo
echo "Updating environment..."
env-update

# Final verification
echo
echo "======================================"
echo "       INSTALLATION COMPLETE"
echo "======================================"

eselect profile show

echo
echo "Enabled services:"
if [[ "$INIT" == openrc ]]; then
    rc-update show
else
    systemctl list-unit-files --state=enabled
fi

echo
echo "Backup saved at: $BACKUP"
echo
echo "Next steps:"
echo "  1. Verify graphics driver and kernel DRM support."
echo "  2. Check SDDM configuration."
echo "  3. Reboot."
echo
echo "No automatic depclean was performed."
echo "No existing kernel or bootloader was modified."

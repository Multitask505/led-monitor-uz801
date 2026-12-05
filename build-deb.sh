#!/bin/bash
#
# Build Debian package for LED Monitor (UZ801) using dpkg-deb
# Usage: ./build-deb.sh [clean]
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

PACKAGE_NAME="led-monitor-uz801"
VERSION="1.0.0"
ARCH="arm64"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Clean build artifacts
if [ "${1:-}" = "clean" ]; then
    log_info "Cleaning build artifacts..."
    rm -rf build
    rm -f ../${PACKAGE_NAME}_${VERSION}_${ARCH}.deb
    rm -f ../${PACKAGE_NAME}_${VERSION}_${ARCH}.buildinfo
    rm -f ../${PACKAGE_NAME}_${VERSION}_${ARCH}.changes
    log_info "Clean complete."
    exit 0
fi

log_info "Building Debian package: ${PACKAGE_NAME}_${VERSION}_${ARCH}"

# Create build directory structure
BUILD_DIR="build/${PACKAGE_NAME}_${VERSION}_${ARCH}"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/DEBIAN"
mkdir -p "$BUILD_DIR/etc/led-monitor"
mkdir -p "$BUILD_DIR/usr/local/bin"
mkdir -p "$BUILD_DIR/usr/local/lib/led-monitor"
mkdir -p "$BUILD_DIR/etc/systemd/system"

# Copy files
log_info "Copying package files..."
cp etc/led-monitor/config.json "$BUILD_DIR/etc/led-monitor/config.json"
cp usr/local/bin/modem-led-monitor "$BUILD_DIR/usr/local/bin/modem-led-monitor"
cp usr/local/bin/wifi-led-monitor "$BUILD_DIR/usr/local/bin/wifi-led-monitor"
cp usr/local/lib/led-monitor/common.sh "$BUILD_DIR/usr/local/lib/led-monitor/common.sh"
cp etc/systemd/system/modem-led-monitor.service "$BUILD_DIR/etc/systemd/system/modem-led-monitor.service"
cp etc/systemd/system/wifi-led-monitor.service "$BUILD_DIR/etc/systemd/system/wifi-led-monitor.service"

# Set permissions
chmod 755 "$BUILD_DIR/usr/local/bin/modem-led-monitor"
chmod 755 "$BUILD_DIR/usr/local/bin/wifi-led-monitor"
chmod 644 "$BUILD_DIR/etc/led-monitor/config.json"
chmod 644 "$BUILD_DIR/usr/local/lib/led-monitor/common.sh"
chmod 644 "$BUILD_DIR/etc/systemd/system/modem-led-monitor.service"
chmod 644 "$BUILD_DIR/etc/systemd/system/wifi-led-monitor.service"

# Create DEBIAN/control
log_info "Creating control file..."
cat > "$BUILD_DIR/DEBIAN/control" <<EOF
Package: $PACKAGE_NAME
Version: $VERSION
Architecture: $ARCH
Maintainer: LED Monitor Team <led-monitor@example.com>
Depends: modemmanager, network-manager, jq, iproute2, iptables
Section: utils
Priority: optional
Description: LED status monitor for UZ801 4G Modem Stick on Debian
 This package provides two systemd services that drive the status LEDs on the
 UZ801 v3.0 4G Modem Stick based on modem and Wi-Fi health.
 .
 Modem LED Monitor (modem-led-monitor):
  - RED (red:power): Modem fault (solid) / searching (blink)
  - BLUE (blue:wan): Modem heartbeat (slow blink when healthy)
 .
 WiFi LED Monitor (wifi-led-monitor):
  - GREEN (green:wlan): WiFi client status (blink = connected, solid = AP ready)
  - RED (red:power): WiFi radio disabled (blink) / AP down (solid)
 .
 The original OpenWrt scripts were from https://github.com/akbar-npj/msm8916-openwrt
 and have been adapted for Debian 13 with systemd and NetworkManager.
EOF

# Create DEBIAN/postinst
cat > "$BUILD_DIR/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e

case "$1" in
    configure)
        # Reload systemd daemon
        systemctl daemon-reload >/dev/null 2>&1 || true

        # Enable services (but don't start them automatically on install)
        systemctl enable modem-led-monitor >/dev/null 2>&1 || true
        systemctl enable wifi-led-monitor >/dev/null 2>&1 || true

        echo "LED Monitor for UZ801 installed successfully."
        echo "Services are enabled but not started. To start them:"
        echo "  sudo systemctl start modem-led-monitor wifi-led-monitor"
        echo ""
        echo "To check status:"
        echo "  sudo systemctl status modem-led-monitor wifi-led-monitor"
        echo ""
        echo "To view logs:"
        echo "  sudo journalctl -u modem-led-monitor -f"
        echo "  sudo journalctl -u wifi-led-monitor -f"
        ;;
esac

exit 0
EOF

# Create DEBIAN/prerm
cat > "$BUILD_DIR/DEBIAN/prerm" <<'EOF'
#!/bin/sh
set -e

case "$1" in
    remove|upgrade|deconfigure)
        # Stop and disable services
        systemctl stop modem-led-monitor >/dev/null 2>&1 || true
        systemctl stop wifi-led-monitor >/dev/null 2>&1 || true
        systemctl disable modem-led-monitor >/dev/null 2>&1 || true
        systemctl disable wifi-led-monitor >/dev/null 2>&1 || true
        ;;
esac

exit 0
EOF

# Create DEBIAN/postrm
cat > "$BUILD_DIR/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e

case "$1" in
    purge)
        # Remove config directory
        rm -rf /etc/led-monitor
        # Remove library directory
        rm -rf /usr/local/lib/led-monitor
        # Reload systemd
        systemctl daemon-reload >/dev/null 2>&1 || true
        ;;
    remove|upgrade|failed-upgrade|abort-install|abort-upgrade|disappear)
        ;;
esac

exit 0
EOF

# Set permissions on DEBIAN scripts
chmod 755 "$BUILD_DIR/DEBIAN/postinst"
chmod 755 "$BUILD_DIR/DEBIAN/prerm"
chmod 755 "$BUILD_DIR/DEBIAN/postrm"

# Build the package
DEB_FILE="../${PACKAGE_NAME}_${VERSION}_${ARCH}.deb"
log_info "Building .deb package..."
dpkg-deb --build --root-owner-group "$BUILD_DIR" "$DEB_FILE"

# Verify
if [ -f "$DEB_FILE" ]; then
    log_info "Package built successfully: $DEB_FILE"
    log_info "Package size: $(du -h "$DEB_FILE" | cut -f1)"
    log_info "Contents:"
    dpkg -c "$DEB_FILE"
else
    log_error "Build failed!"
    exit 1
fi

log_info "Done! Install on UZ801 with:"
log_info "  scp $DEB_FILE user@192.168.4.1:/tmp/"
log_info "  ssh user@192.168.4.1 'sudo dpkg -i /tmp/$(basename "$DEB_FILE")'"
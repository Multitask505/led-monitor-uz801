# LED Monitor for UZ801 on Debian 13

**Initial scripts are from OpenWrt from https://github.com/akbar-npj/msm8916-openwrt**

This project provides LED status monitoring for the **UZ801 v3.0 4G Modem Stick** running Debian 13. It converts the original OpenWrt procd-based scripts to systemd services that work with NetworkManager and ModemManager.

It has been tested on the uz801-v3.0, but it should work on other boards too. Depending on your device tree, you may need to update config.json to reflect the path to your LED sysfs interface

## Hardware

- **Device**: UZ801 v3.0 4G Modem Stick
- **Architecture**: ARM64 (aarch64)
- **OS**: Debian 13 (Trixie)

## LED Mapping

| LED | Sysfs Path | Function |
|-----|------------|----------|
| Red (Power) | `/sys/class/leds/red:power` | Modem fault / WiFi radio disabled |
| Blue (WAN) | `/sys/class/leds/blue:wan` | Modem signal / data activity |
| Green (WLAN) | `/sys/class/leds/green:wlan` | WiFi client status |

## LED Behavior

### Modem LED Monitor (`modem-led-monitor`)

| State | Red (Power) | Blue (WAN) | Description |
|-------|-------------|------------|-------------|
| Modem down | **Solid ON** | OFF | MSS/WWAN/QMI not healthy |
| Searching | **Blink 500ms** | **Blink 1s** | Modem up, not registered |
| Registered (idle) | OFF | **Blink 2s** | Registered, heartbeat active |
| Registered (data) | OFF | **Blink 100ms** | Active data traffic |
| No SIM | OFF | OFF | SIM missing |

### WiFi LED Monitor (`wifi-led-monitor`)

| State | Green (WLAN) | Red (Power) | Description |
|-------|--------------|-------------|-------------|
| Radio disabled | OFF | **Blink 1s** | `nmcli radio wifi off` |
| AP down | OFF | **Solid ON** | AP should be up but isn't |
| AP ready | **Solid ON** | OFF | AP up, no clients |
| Client connected | **Blink 500ms** | OFF | Client(s) connected |
| AP+STA (repeater) | **Blink 100ms** | OFF | Repeater mode active |

## Installation

### From .deb Package (Recommended)

```bash
# Copy package to UZ801
scp led-monitor-uz801_1.0.0_arm64.deb user@192.168.4.1:/tmp/

# Install on UZ801
ssh user@192.168.4.1 'sudo dpkg -i /tmp/led-monitor-uz801_1.0.0_arm64.deb'

# Start services
ssh user@192.168.4.1 'sudo systemctl start modem-led-monitor wifi-led-monitor'
```

### From Source

```bash
# On UZ801
git clone <this-repo>
cd led-monitor-debian
sudo ./deploy.sh user@192.168.4.1
```

## Configuration

Edit `/etc/led-monitor/config.json`:

```json
{
  "device": {
    "model": "uz801",
    "mss_name": "4080000.remoteproc"
  },
  "leds": {
    "modem_fault": "/sys/class/leds/red:power",
    "modem_signal": "/sys/class/leds/blue:wan",
    "modem_data": "/sys/class/leds/blue:wan",
    "wifi": "/sys/class/leds/green:wlan",
    "wifi_fault": "/sys/class/leds/red:power"
  },
  "modem": {
    "qmi_path": "/sys/class/wwan/wwan0qmi0",
    "interface": "wwan0",
    "nm_connection": "lte",
    "modem_index": 0
  },
  "wifi": {
    "interface": "wlan0",
    "ap_ssid": "Openstick",
    "sta_pattern": "*-sta*"
  },
  "timing": {
    "check_interval": 2,
    "reg_poll": 5,
    "keepalive_interval": 2,
    "max_fails": 5,
    "cooldown_secs": 60
  }
}
```

## Service Management

```bash
# Start services
sudo systemctl start modem-led-monitor wifi-led-monitor

# Stop services
sudo systemctl stop modem-led-monitor wifi-led-monitor

# Enable auto-start on boot
sudo systemctl enable modem-led-monitor wifi-led-monitor

# Disable auto-start
sudo systemctl disable modem-led-monitor wifi-led-monitor

# Check status
sudo systemctl status modem-led-monitor wifi-led-monitor
```

## Viewing Logs

```bash
# Follow modem monitor logs
sudo journalctl -u modem-led-monitor -f

# Follow WiFi monitor logs
sudo journalctl -u wifi-led-monitor -f

# View recent logs for both
sudo journalctl -u modem-led-monitor -u wifi-led-monitor -n 50
```

## Building the Package

```bash
# Build .deb package
./build-deb.sh

# Clean build artifacts
./build-deb.sh clean
```

Requires: `dpkg` (standard on Debian) - uses `dpkg-deb` directly, no debhelper needed

## Dependencies

### Runtime (installed by package)
- `modemmanager` - Modem management via ModemManager
- `network-manager` - Network connection management
- `jq` - JSON configuration parsing
- `iproute2` - Network interface statistics (`ip`, `ss`)
- `iptables` - Network utilities

### Build (for `./build-deb.sh`)
- `dpkg` - Provides `dpkg-deb` (standard on Debian)

## Troubleshooting

### Services won't start
```bash
# Check logs
sudo journalctl -u modem-led-monitor -u wifi-led-monitor -n 50

# Verify dependencies
sudo apt-get install -y modemmanager network-manager jq iproute2 iptables
```

### LEDs not responding
```bash
# Check LED sysfs paths exist
ls -la /sys/class/leds/

# Test manual control
echo 1 | sudo tee /sys/class/leds/red:power/brightness
echo 0 | sudo tee /sys/class/leds/red:power/brightness
```

### Modem not detected
```bash
# Check ModemManager
mmcli -L

# Check remoteproc
cat /sys/class/remoteproc/remoteproc*/name
cat /sys/class/remoteproc/remoteproc*/state

# Check WWAN
ls /sys/class/wwan/
```

### WiFi clients not detected
```bash
# Check ARP table
cat /proc/net/arp

# Check NetworkManager
nmcli device status
nmcli -t -f DEVICE,STATE device status | grep wlan0
```

## Attribution

This project is a Debian 13 port of the original OpenWrt LED monitor scripts from:
**https://github.com/akbar-npj/msm8916-openwrt**

The original scripts were designed for OpenWrt with procd, UCI, and ubus. This port adapts them for Debian with systemd, NetworkManager, and direct sysfs LED control.

## License

MIT License - See LICENSE file for details.

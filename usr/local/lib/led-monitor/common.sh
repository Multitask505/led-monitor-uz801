#!/bin/sh
#
# Common library for LED monitor scripts on Debian
# Provides config loading, LED control, logging, and hardware detection
#

CONFIG_FILE="/etc/led-monitor/config.json"

# Load configuration using jq
load_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        echo "Config file $CONFIG_FILE not found" >&2
        return 1
    fi

    # Export config values as environment variables
    export LED_MODEM_FAULT=$(jq -r '.leds.modem_fault' "$CONFIG_FILE")
    export LED_MODEM_SIGNAL=$(jq -r '.leds.modem_signal' "$CONFIG_FILE")
    export LED_MODEM_DATA=$(jq -r '.leds.modem_data' "$CONFIG_FILE")
    export LED_WIFI=$(jq -r '.leds.wifi' "$CONFIG_FILE")
    export LED_WIFI_FAULT=$(jq -r '.leds.wifi_fault' "$CONFIG_FILE")

    export MSS_NAME=$(jq -r '.device.mss_name' "$CONFIG_FILE")
    export QMI_PATH=$(jq -r '.modem.qmi_path' "$CONFIG_FILE")
    export MODEM_INTERFACE=$(jq -r '.modem.interface' "$CONFIG_FILE")
    export NM_CONNECTION=$(jq -r '.modem.nm_connection' "$CONFIG_FILE")
    export MODEM_INDEX=$(jq -r '.modem.modem_index' "$CONFIG_FILE")

    export WIFI_INTERFACE=$(jq -r '.wifi.interface' "$CONFIG_FILE")
    export AP_SSID=$(jq -r '.wifi.ap_ssid' "$CONFIG_FILE")
    export STA_PATTERN=$(jq -r '.wifi.sta_pattern' "$CONFIG_FILE")

    export CHECK_INTERVAL=$(jq -r '.timing.check_interval' "$CONFIG_FILE")
    export REG_POLL=$(jq -r '.timing.reg_poll' "$CONFIG_FILE")
    export KEEPALIVE_INTERVAL=$(jq -r '.timing.keepalive_interval' "$CONFIG_FILE")
    export MAX_FAILS=$(jq -r '.timing.max_fails' "$CONFIG_FILE")
    export COOLDOWN_SECS=$(jq -r '.timing.cooldown_secs' "$CONFIG_FILE")
}

# LED control functions using sysfs
led_set_brightness() {
    local led_path="$1"
    local brightness="$2"

    [ -w "$led_path/brightness" ] || return 1
    echo "$brightness" > "$led_path/brightness" 2>/dev/null
}

led_set_trigger() {
    local led_path="$1"
    local trigger="$2"

    [ -w "$led_path/trigger" ] || return 1
    echo "$trigger" > "$led_path/trigger" 2>/dev/null
}

led_on() {
    local led_path="$1"
    led_set_trigger "$led_path" "none" 2>/dev/null
    led_set_brightness "$led_path" 1
}

led_off() {
    local led_path="$1"
    led_set_trigger "$led_path" "none" 2>/dev/null
    led_set_brightness "$led_path" 0
}

led_blink() {
    local led_path="$1"
    local delay_on="${2:-500}"
    local delay_off="${3:-500}"

    led_set_trigger "$led_path" "timer" 2>/dev/null
    [ -w "$led_path/delay_on" ] && echo "$delay_on" > "$led_path/delay_on" 2>/dev/null
    [ -w "$led_path/delay_off" ] && echo "$delay_off" > "$led_path/delay_off" 2>/dev/null
}

led_blink_fast() {
    led_blink "$1" 100 100
}

led_blink_slow() {
    led_blink "$1" 1000 1000
}

led_heartbeat() {
    local led_path="$1"
    led_set_trigger "$led_path" "heartbeat" 2>/dev/null
}

# Logging wrapper
log_msg() {
    local tag="$1"
    shift
    logger -t "$tag" "$@"
}

# Hardware detection
is_uz801() {
    local model
    model=$(cat /proc/device-tree/model 2>/dev/null | tr -d '\0')
    case "$model" in
        *uz801*|*UZ801*) return 0 ;;
    esac
    return 1
}

get_device_model() {
    cat /proc/device-tree/model 2>/dev/null | tr -d '\0' || echo "unknown"
}

# ModemManager helpers
mm_get_modem_index() {
    mmcli -L 2>/dev/null | grep -m1 -o '/Modem/[0-9]\+' | cut -d/ -f3
}

mm_get_value() {
    local index="$1"
    local key="$2"
    mmcli -m "$index" --output-keyvalue 2>/dev/null | awk -F': ' "/$key/ {print \$2}" | tr -d ' \r\n'
}

mm_modem_registered() {
    local index="$1"
    local st
    st=$(mm_get_value "$index" "modem.3gpp.registration-state")
    [ "$st" = "home" ] || [ "$st" = "roaming" ]
}

mm_modem_sim_missing() {
    local index="$1"
    local reason sim
    reason=$(mm_get_value "$index" "modem.generic.state-failed-reason")
    sim=$(mm_get_value "$index" "modem.generic.sim")
    [ "$reason" = "sim-missing" ] && return 0
    [ -z "$sim" ] || [ "$sim" = "--" ] && return 0
    return 1
}

mm_modem_packet_service_state() {
    local index="$1"
    mm_get_value "$index" "modem.3gpp.packet-service-state"
}

mm_modem_state() {
    local index="$1"
    mm_get_value "$index" "modem.generic.state"
}

# NetworkManager helpers
nm_connection_up() {
    local conn="$1"
    nmcli connection up "$conn" >/dev/null 2>&1
}

nm_connection_down() {
    local conn="$1"
    nmcli connection down "$conn" >/dev/null 2>&1
}

nm_connection_status() {
    local conn="$1"
    nmcli -t -f NAME,TYPE,STATE connection show --active 2>/dev/null | grep "^$conn:"
}

# Remoteproc helpers
find_mss() {
    for r in /sys/class/remoteproc/remoteproc*; do
        [ -r "$r/name" ] || continue
        name=$(cat "$r/name" 2>/dev/null)
        if [ "$name" = "$MSS_NAME" ]; then
            echo "$r"
            return 0
        fi
    done
    return 1
}

mss_running() {
    local rproc
    rproc=$(find_mss) || return 1
    [ -r "$rproc/state" ] || return 1
    [ "$(cat "$rproc/state" 2>/dev/null)" = "running" ]
}

# WWAN helpers
wwan_exists() {
    [ -e "/sys/class/wwan/wwan0" ] && [ -e "$QMI_PATH" ]
}

wwan_traffic_bytes() {
    local r t
    r=$(cat "/sys/class/net/$MODEM_INTERFACE/statistics/rx_bytes" 2>/dev/null) || return 1
    t=$(cat "/sys/class/net/$MODEM_INTERFACE/statistics/tx_bytes" 2>/dev/null) || return 1
    echo $((r + t))
}

wwan_packets() {
    local rx tx
    rx=$(cat "/sys/class/net/$MODEM_INTERFACE/statistics/rx_packets" 2>/dev/null) || echo 0
    tx=$(cat "/sys/class/net/$MODEM_INTERFACE/statistics/tx_packets" 2>/dev/null) || echo 0
    echo "$rx $tx"
}

# WiFi helpers - detect AP clients via ARP table
wifi_ap_clients() {
    # Count entries in ARP table for the WiFi interface (excluding the gateway itself)
    grep " $WIFI_INTERFACE$" /proc/net/arp 2>/dev/null | grep -v "^$(ip route show dev "$WIFI_INTERFACE" | grep -o 'src [0-9.]\+' | cut -d' ' -f2) " | wc -l
}

wifi_ap_up() {
    # Check if interface is up and has the AP SSID active
    nmcli -t -f DEVICE,STATE device status 2>/dev/null | grep -q "^$WIFI_INTERFACE:connected"
}

wifi_radio_enabled() {
    nmcli radio wifi 2>/dev/null | grep -q "^enabled$"
}

# Find station interface (if any)
find_sta_if() {
    for n in /sys/class/net/*; do
        case "${n##*/}" in
            *-sta*) echo "${n##*/}"; return 0 ;;
        esac
    done
    return 1
}

sta_uplink_active() {
    local sta_if
    sta_if=$(find_sta_if) || return 1
    [ -n "$sta_if" ] || return 1
    # Check if STA interface has an IPv4 address
    ip -4 addr show dev "$sta_if" 2>/dev/null | grep -q "inet "
}

# Load config on source
load_config
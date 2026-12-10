#!/usr/bin/env bash
# Helpers shared by all Pi tests (sourced, not run).

say() { echo "[$(date +%H:%M:%S)] $*"; }

start_log() {
    mkdir -p "$DIR/logs"
    LOG="$DIR/logs/${1}_$(hostname)_$(date +%Y%m%d_%H%M%S).log"
    exec > >(tee "$LOG") 2>&1
}

if [ "$(id -u)" = 0 ]; then SUDO=""; else SUDO="sudo"; fi
WIFI_TURNED_OFF=0
VALID=1

# Interfaces other than lo (and $1) with an IPv4 address that are running (LOWER_UP).
# Fast DDS announces exactly these; any of them left with Wi-Fi off hides the bug.
other_running_ifaces() {
    local ifc out=""
    for ifc in $(ip -o -4 addr show | awk '{print $2}' | sort -u); do
        [ "$ifc" = lo ] && continue
        [ -n "${1:-}" ] && [ "$ifc" = "$1" ] && continue
        ip -o link show "$ifc" | grep -q LOWER_UP && out="$out $ifc"
    done
    echo "$out"
}

precheck() {
    if [ "${NO_WIFI_OFF:-0}" != 1 ] && [ -n "${SSH_CONNECTION:-}" ] && [ -z "${TMUX:-}" ]; then
        say "ERROR: you are on SSH without tmux. Wi-Fi off will cut this session."
        say "       Run:  tmux new -s wifitest   then start the script again inside it."
        say "       After the run: ssh back in, 'tmux attach -t wifitest', or read the log in logs/."
        exit 2
    fi
    command -v nmcli >/dev/null || { say "ERROR: nmcli not found (NetworkManager). See ros_failurs.md section 8."; exit 2; }
    if [ -n "$SUDO" ] && [ "${NO_WIFI_OFF:-0}" != 1 ]; then
        say "sudo is needed for nmcli (asked once):"
        $SUDO -v || exit 2
    fi
    WIFI_IF=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="wifi"{print $1; exit}')
    [ -z "$WIFI_IF" ] && { say "ERROR: no Wi-Fi device found by nmcli"; exit 2; }
    ip -br a
    if ! ip -o -4 addr show "$WIFI_IF" | grep -q inet; then
        say "ERROR: $WIFI_IF has no IPv4 address. Connect to Wi-Fi first (start 'on the surface')."
        exit 2
    fi
    local extra; extra=$(other_running_ifaces "$WIFI_IF")
    if [ -n "$extra" ]; then
        say "ERROR: these interfaces keep an IPv4 address and would hide the bug:$extra"
        say "       (e.g. eth0 with a cable: unplug it; tailscale0: 'sudo tailscale down')."
        exit 2
    fi
}

wifi_off() {
    if [ "${NO_WIFI_OFF:-0}" = 1 ]; then
        say "NO_WIFI_OFF=1: skipping Wi-Fi off (dry run, verdict will be INVALID)"
        VALID=0
        return
    fi
    say "turning Wi-Fi OFF (SSH will drop now; the test keeps running)"
    $SUDO nmcli radio wifi off || { say "ERROR: nmcli radio wifi off failed"; exit 2; }
    WIFI_TURNED_OFF=1
    for _ in $(seq 20); do
        ip -o -4 addr show "$WIFI_IF" 2>/dev/null | grep -q inet || break
        sleep 1
    done
    sleep 2
    ip -br a
    if ip -o -4 addr show "$WIFI_IF" 2>/dev/null | grep -q inet; then
        say "WARNING: $WIFI_IF still has an IPv4 address"; VALID=0
    fi
    local extra; extra=$(other_running_ifaces)
    [ -n "$extra" ] && { say "WARNING: still running with an IPv4 address:$extra"; VALID=0; }
}

wifi_restore() {
    [ "$WIFI_TURNED_OFF" = 1 ] || return 0
    WIFI_TURNED_OFF=0
    if $SUDO nmcli radio wifi on; then
        say "Wi-Fi turned back on, waiting for an IP..."
        for _ in $(seq 30); do
            ip -o -4 addr show "$WIFI_IF" 2>/dev/null | grep -q inet && break
            sleep 1
        done
        ip -br a show "$WIFI_IF"
    else
        say "ERROR: could not turn Wi-Fi back on! On the Pi: sudo nmcli radio wifi on"
    fi
}

verdict() {  # verdict <got> <expected>
    echo
    say "RESULT: $1 with Wi-Fi off (expected: $2)"
    if [ "$VALID" = 0 ]; then
        say "VERDICT: INVALID - only lo may have an IPv4 address while Wi-Fi is off (see above)."
    elif [ "$1" = "$2" ]; then
        say "VERDICT: as expected"
    else
        say "VERDICT: NOT as expected - send this log"
    fi
}

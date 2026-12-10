#!/usr/bin/env bash
# Shared part of run_bug.sh / run_fix.sh / run_localhost.sh. Not meant to be run directly.
#
# What one run does (same situation as at the pool):
#   1. starts a ROS 2 Jazzy container on the HOST network (like docker-compose.bench.yml)
#   2. starts server.py (a ROS service, plays mavros / rc_override_node) while Wi-Fi is ON
#   3. checks a client can call it (Wi-Fi ON)
#   4. turns Wi-Fi OFF (nmcli, removes the wlan0 IP - like losing Wi-Fi underwater)
#   5. starts a NEW client.py (plays `ros2 service call` / `./bs ...` after `sleep 30`)
#   6. turns Wi-Fi back ON and removes the container (also on Ctrl+C or error)
#
# Each script sets: NAME, EXTRA_ENV (shell code run before python in the container),
# EXPECT (found | not_found).
#
# NO_WIFI_OFF=1 ./run_xxx.sh  -> skips step 4 (only checks the docker/ROS part works).

set -u
DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
mkdir -p "$DIR/logs"
LOG="$DIR/logs/${NAME}_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee "$LOG") 2>&1

C="wifi_repro_$NAME"
IMAGE=ros:jazzy-ros-base
R="source /opt/ros/jazzy/setup.bash && $EXTRA_ENV"
WIFI_TURNED_OFF=0

say() { echo "[$(date +%H:%M:%S)] $*"; }

cleanup() {
    say "--- cleanup"
    if [ "$WIFI_TURNED_OFF" = 1 ]; then
        nmcli radio wifi on && say "Wi-Fi turned back on"
    fi
    docker rm -f "$C" >/dev/null 2>&1
    say "log saved: $LOG"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Interfaces other than lo that have an IPv4 address AND are running (LOWER_UP).
# Fast DDS announces exactly these; any of them still there with Wi-Fi off hides the bug.
other_running_ifaces() {
    local ifc out=""
    for ifc in $(ip -o -4 addr show | awk '{print $2}' | sort -u); do
        [ "$ifc" = lo ] && continue
        [ -n "${1:-}" ] && [ "$ifc" = "$1" ] && continue
        ip -o link show "$ifc" | grep -q LOWER_UP && out="$out $ifc"
    done
    echo "$out"
}

say "=== run: $NAME   (expected with Wi-Fi off: $EXPECT)"
say "env in container: ROS_DOMAIN_ID=77 ROS_LOCALHOST_ONLY=0, extra: '${EXTRA_ENV:-none}'"
ip -br a

# --- pre-checks --------------------------------------------------------------
WIFI_IF=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="wifi"{print $1; exit}')
[ -z "$WIFI_IF" ] && { say "ERROR: no Wi-Fi device found by nmcli"; exit 2; }
if ! ip -o -4 addr show "$WIFI_IF" | grep -q inet; then
    say "ERROR: $WIFI_IF has no IPv4 address. Connect to Wi-Fi first (the server must start 'on the surface')."
    exit 2
fi
extra=$(other_running_ifaces "$WIFI_IF")
if [ -n "$extra" ]; then
    say "ERROR: these interfaces keep an IPv4 address and would hide the bug:$extra"
    say "       e.g. tailscale0 -> run 'sudo tailscale down' (and 'sudo tailscale up' afterwards)."
    exit 2
fi
docker image inspect "$IMAGE" >/dev/null 2>&1 || { say "pulling $IMAGE"; docker pull "$IMAGE" || exit 2; }

# --- 1. container ------------------------------------------------------------
docker rm -f "$C" >/dev/null 2>&1
docker run -d --rm --name "$C" --network host \
    -e ROS_DOMAIN_ID=77 -e ROS_LOCALHOST_ONLY=0 \
    -v "$DIR":/r:ro "$IMAGE" sleep infinity >/dev/null || exit 2
say "container $C started (host network)"

# --- 2. server, Wi-Fi ON -------------------------------------------------------
docker exec "$C" bash -c "$R exec python3 -u /r/server.py" 2>&1 | sed -u 's/^/    [server] /' &
sleep 3

# --- 3. sanity check, Wi-Fi ON -------------------------------------------------
say "client with Wi-Fi ON (sanity check):"
out=$(docker exec "$C" bash -c "$R python3 -u /r/client.py 10" 2>&1)
echo "$out" | sed 's/^/    [client] /'
if ! echo "$out" | grep -q "call OK"; then
    say "ERROR: the client does not work even with Wi-Fi on -> setup problem, not the bug."
    exit 3
fi

# --- 4. Wi-Fi OFF --------------------------------------------------------------
if [ "${NO_WIFI_OFF:-0}" = 1 ]; then
    say "NO_WIFI_OFF=1: skipping Wi-Fi off (dry run)"
else
    say "turning Wi-Fi OFF"
    nmcli radio wifi off || { say "ERROR: nmcli radio wifi off failed"; exit 2; }
    WIFI_TURNED_OFF=1
    for _ in $(seq 20); do
        ip -o -4 addr show "$WIFI_IF" 2>/dev/null | grep -q inet || break
        sleep 1
    done
    sleep 2
    ip -br a
fi
VALID=1
if ip -o -4 addr show "$WIFI_IF" 2>/dev/null | grep -q inet; then
    [ "${NO_WIFI_OFF:-0}" = 1 ] || { say "WARNING: $WIFI_IF still has an IPv4 address"; }
    VALID=0
fi
extra=$(other_running_ifaces)
[ -n "$extra" ] && { say "WARNING: still running with an IPv4 address:$extra"; VALID=0; }

# --- 5. NEW client, Wi-Fi OFF ----------------------------------------------------
say "NEW client with Wi-Fi OFF:"
out=$(docker exec "$C" bash -c "$R python3 -u /r/client.py 15" 2>&1)
echo "$out" | sed 's/^/    [client] /'
if echo "$out" | grep -q "call OK"; then GOT=found; else GOT=not_found; fi

# --- verdict -------------------------------------------------------------------
echo
say "RESULT: service $GOT with Wi-Fi off (expected: $EXPECT)"
if [ "$VALID" = 0 ]; then
    say "VERDICT: INVALID - only lo should have an IPv4 address while Wi-Fi is off (see above)."
elif [ "$GOT" = "$EXPECT" ]; then
    say "VERDICT: as expected"
else
    say "VERDICT: NOT as expected - send this log"
fi

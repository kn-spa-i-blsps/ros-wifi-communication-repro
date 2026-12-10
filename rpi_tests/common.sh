#!/usr/bin/env bash
# Shared part of the Pi tests. Not meant to be run directly.
#
# Differences from laptop_tests/common.sh:
#   - Turning Wi-Fi off cuts your SSH session. Run inside tmux (the script refuses
#     over SSH without it) and ignore SIGHUP, so Wi-Fi always comes back on.
#   - nmcli runs with sudo (asked once at the start).
#   - IMAGE can be overridden, e.g. IMAGE=ghcr.io/kn-spa-i-blsps/bluespark:latest
#     to use the image already on the Pi instead of downloading ros:jazzy-ros-base.
#
# Mechanism test (run_bug.sh / run_fix.sh / run_localhost.sh), one run:
#   1. a ROS 2 Jazzy container on the HOST network, ROS_DOMAIN_ID=77
#      (does not touch bluespark_bench on 42, nothing drives the thrusters)
#   2. server.py (a ROS service, plays mavros / rc_override_node) with Wi-Fi ON
#   3. sanity check: a client calls it with Wi-Fi ON
#   4. Wi-Fi OFF (sudo nmcli radio wifi off: removes the wlan0 IP, like underwater)
#   5. a NEW client.py (plays `ros2 service call` / `./bs ...` after `sleep 30`)
#   6. Wi-Fi back ON, container removed (also on Ctrl+C or error)
#
# Each run script sets NAME, EXTRA_ENV, EXPECT (found | not_found).
# NO_WIFI_OFF=1 ./run_xxx.sh -> dry run, Wi-Fi is not touched.

set -u
trap '' HUP     # SSH drops when Wi-Fi goes off: keep running and restore Wi-Fi

DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
source "$DIR/lib.sh"
start_log "$NAME"

C="wifi_repro_$NAME"
IMAGE="${IMAGE:-ros:jazzy-ros-base}"
R="source /opt/ros/jazzy/setup.bash && $EXTRA_ENV"

cleanup() {
    say "--- cleanup"
    wifi_restore
    docker rm -f "$C" >/dev/null 2>&1
    say "log saved: $LOG"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

say "=== run: $NAME   (expected with Wi-Fi off: $EXPECT)"
say "image: $IMAGE   env in container: ROS_DOMAIN_ID=77 ROS_LOCALHOST_ONLY=0, extra: '${EXTRA_ENV:-none}'"
precheck

docker image inspect "$IMAGE" >/dev/null 2>&1 || { say "pulling $IMAGE (needs Wi-Fi)"; docker pull "$IMAGE" || exit 2; }

# --- 1. container ------------------------------------------------------------
docker rm -f "$C" >/dev/null 2>&1
docker run -d --rm --name "$C" --network host --user 0 \
    -e ROS_DOMAIN_ID=77 -e ROS_LOCALHOST_ONLY=0 \
    -v "$DIR":/r:ro --entrypoint sleep "$IMAGE" infinity >/dev/null || exit 2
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
wifi_off

# --- 5. NEW client, Wi-Fi OFF ----------------------------------------------------
say "NEW client with Wi-Fi OFF:"
out=$(docker exec "$C" bash -c "$R python3 -u /r/client.py 15" 2>&1)
echo "$out" | sed 's/^/    [client] /'
if echo "$out" | grep -q "call OK"; then GOT=found; else GOT=not_found; fi

verdict "$GOT" "$EXPECT"

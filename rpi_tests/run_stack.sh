#!/usr/bin/env bash
# Run 4 - the REAL bench stack (the test that matters before the pool).
#
# Needs: the stack running and started with Wi-Fi ON ("on the surface"):
#   cd ~/bluespark && ./bs start          (or: docker compose -f docker-compose.bench.yml up -d)
# Then, inside tmux:  ./run_stack.sh
#
# With Wi-Fi off it starts NEW processes in bluespark_bench, exactly like
# `sleep 30 && ./bs ...` at the pool:
#   - ros2 service call /control/set_heave {pwm_value: 1500}   (1500 = neutral, no thrust)
#   - ros2 topic echo --once /mavros/state
# Expected: answered if the container has the Fast DDS profile
# (FASTRTPS_DEFAULT_PROFILES_FILE, config/fastdds_localhost.xml), timeout without it.
# Safety: refuses to run if the vehicle is armed. Nothing here arms or spins thrusters.
#
# NO_WIFI_OFF=1 ./run_stack.sh -> dry run, Wi-Fi is not touched.

set -u
trap '' HUP

DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
source "$DIR/lib.sh"
start_log stack

C="${CONTAINER:-bluespark_bench}"
R="source /opt/ros/jazzy/setup.bash && source /workspace/install/setup.bash &&"
CALL="timeout 20 ros2 service call /control/set_heave bluespark_interfaces/srv/SetRCOverride '{pwm_value: 1500}'"
STATE="timeout 15 ros2 topic echo --once /mavros/state"

cleanup() {
    say "--- cleanup"
    wifi_restore
    say "log saved: $LOG"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

in_stack() { docker exec "$C" bash -c "$R $1" 2>&1 | grep -v "WARN.*\(ROS_LOCALHOST_ONLY\|localhost_only\)"; return "${PIPESTATUS[0]}"; }

say "=== run: stack (real bluespark_bench)"
precheck

if [ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null)" != true ]; then
    say "ERROR: $C is not running. Start it with Wi-Fi on: ./bs start"
    exit 2
fi
say "$C started at: $(docker inspect -f '{{.State.StartedAt}}' "$C") (must be BEFORE Wi-Fi off)"

PROFILE=$(docker exec "$C" printenv FASTRTPS_DEFAULT_PROFILES_FILE 2>/dev/null)
if [ -n "$PROFILE" ] && docker exec "$C" test -r "$PROFILE"; then
    say "Fast DDS profile in the container: $PROFILE -> expected: answered with Wi-Fi off"
    EXPECT=answered
else
    say "No Fast DDS profile in the container (FASTRTPS_DEFAULT_PROFILES_FILE='${PROFILE}') -> expected: timeout (the bug)"
    EXPECT=timeout
fi
docker exec "$C" printenv | grep -E "^ROS_|^FASTRTPS" | sed 's/^/    /'

# --- safety + sanity, Wi-Fi ON ---------------------------------------------------
say "/mavros/state with Wi-Fi ON:"
st=$(in_stack "$STATE"); echo "$st" | sed 's/^/    /'
if echo "$st" | grep -q "armed: true"; then
    say "ERROR: the vehicle is ARMED. Disarm first (./bs disarm). Not running."
    exit 2
fi
echo "$st" | grep -q "connected:" || say "WARNING: no /mavros/state answer with Wi-Fi on (stack still starting? no Pixhawk?)"

say "set_heave 1500 with Wi-Fi ON (sanity check):"
t0=$(date +%s.%N); out=$(in_stack "$CALL"); rc=$?; t1=$(date +%s.%N)
echo "$out" | sed 's/^/    /'
if [ $rc != 0 ] || ! echo "$out" | grep -q "success=True"; then
    say "ERROR: the call fails even with Wi-Fi on (rc=$rc) -> stack problem, not the bug. Check ./bs status."
    exit 3
fi
say "answered in $(awk "BEGIN{printf \"%.1f\", $t1 - $t0}") s (includes ros2 CLI start-up)"

# --- Wi-Fi OFF ---------------------------------------------------------------------
wifi_off

say "NEW set_heave 1500 with Wi-Fi OFF:"
t0=$(date +%s.%N); out=$(in_stack "$CALL"); rc=$?; t1=$(date +%s.%N)
echo "$out" | sed 's/^/    /'
if [ $rc = 0 ] && echo "$out" | grep -q "success=True"; then
    GOT=answered; say "answered in $(awk "BEGIN{printf \"%.1f\", $t1 - $t0}") s"
else
    GOT=timeout; say "no answer (rc=$rc, 124 = timed out)"
fi

say "NEW /mavros/state with Wi-Fi OFF:"
st=$(in_stack "$STATE"); rc=$?
echo "$st" | sed 's/^/    /'
if echo "$st" | grep -q "connected:"; then say "mavros: answered"; else say "mavros: no answer (rc=$rc)"; fi

verdict "$GOT" "$EXPECT"

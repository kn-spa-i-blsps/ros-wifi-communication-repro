# ROS 2 Wi-Fi loss reproduction

Why BlueSpark commands started underwater (`sleep 30 && ./bs ...`) hang: every ROS
process advertises the Wi-Fi IP once, at start; when Wi-Fi drops, the IP is removed and
a NEW process cannot find nodes started on the surface. Fix: the Fast DDS profile
`config/fastdds_localhost.xml` in the bluespark repo (keeps ROS on 127.0.0.1 + shared
memory).

Each test prints a VERDICT (`as expected` / `NOT as expected` / `INVALID`) and saves a
log in its `logs/` folder. Wi-Fi is always turned back on at the end.

## laptop_tests/

Run on a laptop with Docker. `run_bug.sh`, `run_fix.sh`, `run_localhost.sh`; turn off
Tailscale first (`sudo tailscale down`). Results from 2026-12-10 are in `laptop_tests/logs/`:
all three as expected.

## rpi_tests/

>NOTE: try using run_stack first

Copy this folder to the Pi , then **inside tmux**
(`tmux new -s wifitest`): Wi-Fi off cuts SSH; the test keeps running. Reconnect and
`tmux attach -t wifitest`, or read `logs/`. Asks for sudo once (nmcli).

| Script | What | Expected with Wi-Fi off |
| :-- | :-- | :-- |
| `run_bug.sh` | test container, ROS default (bench settings) | not found |
| `run_localhost.sh` | test container, `ROS_LOCALHOST_ONLY=1` | not found (Jazzy) |
| `run_fix.sh` | test container, the profile (`lo_only.xml` = `config/fastdds_localhost.xml`) | found |
| `run_stack.sh` | the REAL `bluespark_bench` stack: `/control/set_heave 1500` + `/mavros/state` from new processes | answered if the container has the profile, timeout if not |

- `run_bug/localhost/fix` use domain 77 and do not touch the stack. They need
  `ros:jazzy-ros-base` (downloaded once, with Wi-Fi), or the image already on the Pi:
  `IMAGE=ghcr.io/kn-spa-i-blsps/bluespark:latest ./run_fix.sh`.
- `run_stack.sh` needs the stack started with Wi-Fi on (`./bs start`). It refuses if the
  vehicle is armed; 1500 = neutral, nothing spins. Run it once on a branch without the
  fix (expect timeout) and once with it (expect answered).
- `INVALID` means another interface kept an IPv4 address with Wi-Fi off (e.g. `eth0` on
  a cable): that hides the bug, unplug it and repeat.
- `NO_WIFI_OFF=1 ./run_xxx.sh` = dry run, Wi-Fi is not touched (verdict INVALID).

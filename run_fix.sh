#!/usr/bin/env bash
# Run 2 - the fix: Fast DDS profile lo_only.xml (only 127.0.0.1 + shared memory).
# Expected: found with Wi-Fi off.
NAME=fix EXTRA_ENV="export FASTRTPS_DEFAULT_PROFILES_FILE=/r/lo_only.xml &&" EXPECT=found
source "$(dirname "$(realpath "$0")")/common.sh"

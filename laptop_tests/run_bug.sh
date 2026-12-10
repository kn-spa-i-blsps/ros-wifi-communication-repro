#!/usr/bin/env bash
# Run 1 - the bug: bench settings (ROS_LOCALHOST_ONLY=0). Expected: NOT found with Wi-Fi off.
NAME=bug EXTRA_ENV="" EXPECT=not_found
source "$(dirname "$(realpath "$0")")/common.sh"

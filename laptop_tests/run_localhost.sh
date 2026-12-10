#!/usr/bin/env bash
# Run 3 - ROS_LOCALHOST_ONLY=1 (what was tried at the pool). On Jazzy this does NOT pin
# Fast DDS to 127.0.0.1. Expected: NOT found with Wi-Fi off.
NAME=localhost EXTRA_ENV="export ROS_LOCALHOST_ONLY=1 &&" EXPECT=not_found
source "$(dirname "$(realpath "$0")")/common.sh"

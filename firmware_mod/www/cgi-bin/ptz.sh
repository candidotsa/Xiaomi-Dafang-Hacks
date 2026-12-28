#!/bin/sh
# GET ptz.sh?dir=up|down|left|right&time=<seconds>
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"

require_same_origin
read_request
DIR=$(param dir)
is_one_of "$DIR" up down left right || json_fail "Unknown direction"
TIME=$(param time) || TIME=0.3
is_decimal "$TIME" || json_fail "Invalid time"
# 0.3 s (the default of the integration) is one step of the old web page
STEPS=$(awk -v t="$TIME" 'BEGIN { s = int(t * 333 + 0.5); if (s < 10) s = 10; if (s > 1000) s = 1000; print s }')
motor "$DIR" "$STEPS" > /dev/null 2>&1
json_ok

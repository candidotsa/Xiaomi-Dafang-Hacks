#!/bin/sh
# POST action.sh with cmd=<name>; names are listed in scripts/camera_control.sh
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"
. "$SD/scripts/camera_control.sh"

require_post
read_request
run_action "$(param cmd)" > /dev/null 2>&1 < /dev/null || json_fail "Unknown command or command failed"
json_ok

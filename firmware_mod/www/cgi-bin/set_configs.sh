#!/bin/sh
# POST set_configs.sh?conf=system|mqtt|video|motion|osd|network|storage|timelapse|night
# Only the fields that are sent are changed; each one is validated first.
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"
. "$SD/scripts/camera_control.sh"
. "$SD/scripts/web_config.sh"

require_post
read_request
CONF_NAME=$(param conf)
is_one_of "$CONF_NAME" system mqtt video motion osd network storage timelapse night || json_fail "Unknown configuration"

exec 3>&1
REPLY_ON_FD3=1
"save_$CONF_NAME" > /dev/null 2>&1 < /dev/null
json_ok

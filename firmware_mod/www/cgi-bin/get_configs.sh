#!/bin/sh
# GET get_configs.sh?conf=system|mqtt|video|motion|osd|network|storage|timelapse|night
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"
. "$SD/scripts/web_config.sh"

read_request
CONF_NAME=$(param conf)
is_one_of "$CONF_NAME" system mqtt video motion osd network storage timelapse night || json_fail "Unknown configuration"

json_head
printf '{\n'
"config_$CONF_NAME"
printf '"NULL":"NULL"\n}\n'

#!/bin/sh
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_same_origin
json_head
printf '{"error":"false"}\n'
# answers first: the restart waits two seconds
/bin/sh "$SD/scripts/reboot.sh" reboot

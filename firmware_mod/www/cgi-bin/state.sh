#!/bin/sh
# GET state.sh: which camera functions are on, for the switches of the Live page
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"

json_head
printf '{\n'
for f in night_mode auto_night_mode motion_detection recording timelapse ir_led ir_cut blue_led yellow_led calibrate_on_start; do
	case "$($f status 2>/dev/null)" in
		ON) s=on ;;
		OFF) s=off ;;
		*) s=unknown ;;
	esac
	printf '"%s":"%s",\n' "$f" "$s"
done
printf '"error":"false"\n}\n'

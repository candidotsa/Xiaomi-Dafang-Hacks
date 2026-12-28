#!/bin/sh
# GET preset.sh?action=go_preset&num=0..4
# GET preset.sh?action=get_presets
# POST preset.sh with action=set_preset&num=0..4 (saves the current position)
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"

require_same_origin
read_request
ACTION=$(param action)
NUM=$(param num)
FILE="$CONF/ptz_presets.conf"
conf_init ptz_presets.conf

preset_name() {
	case "$1" in
		0) echo home ;;
		1) echo left ;;
		2) echo top ;;
		3) echo right ;;
		4) echo bottom ;;
		*) return 1 ;;
	esac
}

case "$ACTION" in
	get_presets)
		json_head
		printf '{\n'
		for n in 0 1 2 3 4; do
			printf '"%s":"%s",\n' "$n" "$(preset_name $n)"
		done
		printf '"error":"false"\n}\n'
		;;
	go_preset)
		NAME=$(preset_name "$NUM") || json_fail "Unknown preset"
		"$SD/scripts/PTZpresets.sh" preset "$NAME" > /dev/null 2>&1 || json_fail "Could not move to the preset" "500 Internal Server Error"
		json_ok
		;;
	set_preset)
		require_post
		NAME=$(preset_name "$NUM") || json_fail "Unknown preset"
		X=$(motor status horizontal)
		Y=$(motor status vertical)
		is_uint "$X" && is_uint "$Y" || json_fail "Could not read the position" "500 Internal Server Error"
		jq --arg n "$NAME" --argjson x "$X" --argjson y "$Y" '.presets[$n] = {x: $x, y: $y}' "$FILE" > "$FILE.tmp" || json_fail "Could not save" "500 Internal Server Error"
		cat "$FILE.tmp" > "$FILE"
		rm -f "$FILE.tmp"
		json_ok
		;;
	*)
		json_fail "Unknown action"
		;;
esac

#!/bin/sh
# List of the hours (or days) that have motion videos, newest first.
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

DIR="$SD/DCIM/Motion/Videos"

json_head
printf '{"records":[\n'
SEP=
for d in $(cd "$DIR" 2>/dev/null && find . -type d | sed 's|^\./||' | sort -r); do
	case "$d" in
		[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/[0-9][0-9]) label="Date: ${d%/*} Time: ${d#*/}:00" ;;
		[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
			# a day folder is only listed when the videos are directly in it
			ls "$DIR/$d" | grep -q '\.mp4$' || continue
			label="Date: $d" ;;
		*) continue ;;
	esac
	printf '%s{"datetime":"%s","dirname":"%s"}' "$SEP" "$label" "$(printf '%s' "$d" | tr '-' '/')"
	SEP=',
'
done
printf '\n]}\n'

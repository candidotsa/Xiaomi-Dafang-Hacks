#!/bin/sh
# POST eventsfiledel.sh, file=YYYY/MM/DD[/HH]/<name>.mp4: deletes a motion video
# and its picture. dir=YYYY/MM/DD[/HH]: deletes all the videos of that folder.
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_post
read_request
if FILE=$(param file); then
	DIRNAME=${FILE%/*}
	NAME=${FILE##*/}
	case "$NAME" in
		[A-Za-z0-9_]*.mp4) is_chars "$NAME" 'A-Za-z0-9_.-' 64 || json_fail "Invalid file" ;;
		*) json_fail "Invalid file" ;;
	esac
else
	DIRNAME=$(param dir)
	NAME=
fi
case "$DIRNAME" in
	[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]) SUB= ;;
	[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9][0-9]) SUB="/${DIRNAME##*/}" ;;
	*) json_fail "Invalid folder" ;;
esac
VIDEOS="$SD/DCIM/Motion/Videos"
DAY=$(printf '%s' "$DIRNAME" | cut -d / -f 1-3 | tr '/' '-')
DIR="$VIDEOS/$DAY$SUB"
[ -d "$DIR" ] || json_fail "Not found" "404 Not Found"

if [ "$NAME" ]; then
	[ -f "$DIR/$NAME" ] || json_fail "Not found" "404 Not Found"
	rm -f "$DIR/$NAME" "$DIR/${NAME%.mp4}.jpg"
	[ -f "$DIR/$NAME" ] && json_fail "Could not delete it. Is the card read-only?" "500 Internal Server Error"
else
	find "$DIR" -maxdepth 1 -type f \( -name '*.mp4' -o -name '*.jpg' \) -exec rm -f {} +
	ls "$DIR" | grep -q '\.mp4$' && json_fail "Could not delete them. Is the card read-only?" "500 Internal Server Error"
fi
# only goes away when it is empty
rmdir "$DIR" 2>/dev/null
[ "$SUB" ] && rmdir "$VIDEOS/$DAY" 2>/dev/null
json_ok

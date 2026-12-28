#!/bin/sh
# GET eventsfile.sh?dirname=YYYY/MM/DD[/HH]
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
DIRNAME=$(param dirname)
case "$DIRNAME" in
	[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]) SUB= ;;
	[0-9][0-9][0-9][0-9]/[0-9][0-9]/[0-9][0-9]/[0-9][0-9]) SUB="/${DIRNAME##*/}" ;;
	*) json_fail "Invalid folder" ;;
esac
DAY=$(printf '%s' "$DIRNAME" | cut -d / -f 1-3 | tr '/' '-')
DIR="$SD/DCIM/Motion/Videos/$DAY$SUB"

json_head
printf '{"error":"false","date":"%s","records":[\n' "$DAY"
SEP=
for f in $(ls -r "$DIR" 2>/dev/null | grep '^[A-Za-z0-9_.-]*\.mp4$'); do
	base=${f%.mp4}
	thumb=
	[ -s "$DIR/$base.jpg" ] && thumb="$base.jpg"
	# file names look like 2026-12-28_19-05-00.mp4
	time=$(printf '%s' "$base" | sed -n 's/.*_\([0-9][0-9]\)-\([0-9][0-9]\)-\([0-9][0-9]\)$/\1:\2:\3/p')
	printf '%s{"time":"Time: %s","filename":"%s","thumbfilename":"%s"}' "$SEP" "${time:-$base}" "$f" "$thumb"
	SEP=',
'
done
printf '\n]}\n'

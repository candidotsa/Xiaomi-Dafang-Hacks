#!/bin/sh
# GET listen.sh: the sound of the microphone, for "Listen" on the Live page.
# GET listen.sh?get=format: {"format":"PCM","rate":"8000"}
# Only the sound is asked from the RTSP server, not the video. One listener at a
# time, for at most 15 minutes. PCM is 16 bit big endian, mono.
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
F="$SD/config/rtspserver.conf"
FORMAT=$(conf_get "$F" AUDIOFORMAT)
RATE=$(conf_get "$F" AUDIOOUTBR)
PORT=$(conf_get "$F" PORT)
LOGIN=$(conf_get "$F" USERNAME)
[ "$LOGIN" ] && LOGIN="$LOGIN:$(conf_get "$F" USERPASSWORD)@"
case "$FORMAT" in
	# with the echo cancellation controlscripts/rtsp uses 8000 Hz
	PCM | PCMU) case "$(conf_get "$F" AECFILTER)" in ON | true) RATE=8000 ;; esac ;;
	MP3) ;;
	*) json_fail "Set the audio format to PCM on the RTSP page to listen here" "409 Conflict" ;;
esac

if [ "$(param get)" = format ]; then
	json_head
	printf '{"error":"false","format":"%s","rate":"%s"}\n' "$FORMAT" "$(json_escape "$RATE")"
	exit 0
fi

[ -f /run/rtsp.pid ] || json_fail "RTSP is off" "409 Conflict"
# let go of by itself when openRTSP ends
exec 8> /tmp/listen.lock
for try in 1 2 3 4; do
	flock -n 8 && break
	[ "$try" = 4 ] && json_fail "Somebody is already listening" "409 Conflict"
	sleep 1
done
TYPE=application/octet-stream
[ "$FORMAT" = MP3 ] && TYPE=audio/mpeg
printf 'Content-Type: %s\r\nCache-Control: no-store\r\n\r\n' "$TYPE"
export LD_LIBRARY_PATH="$SD/lib:/thirdlib:/system/lib"
exec "$SD/bin/openRTSP" -a -t -d 900 "rtsp://${LOGIN}127.0.0.1:${PORT:-8554}/unicast" 2> /dev/null < /dev/null

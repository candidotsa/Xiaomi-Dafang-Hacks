#!/bin/sh
# POST speaker.sh?vol=0-100: plays the body on the speaker of the camera.
# Body: PCM without a header, 16 bit little endian, mono, 8000 Hz (all that
# audioplay understands), at most 30 seconds.
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_post
QUERY="$QUERY_STRING"
VOL=$(param vol) || VOL=60
is_int_range "$VOL" 0 100 || json_fail "Invalid volume"
is_uint "$CONTENT_LENGTH" && [ "$CONTENT_LENGTH" -gt 0 ] || json_fail "No sound received"
[ "$CONTENT_LENGTH" -le 480000 ] || json_fail "At most 30 seconds" "413 Payload Too Large"

# shared with rtsptalk; let go of by itself when the program that has it ends
exec 9> /tmp/speaker.lock
flock -n 9 || json_fail "The speaker is busy" "409 Conflict"
SOUND=/tmp/speaker.pcm
{
	head -c "$CONTENT_LENGTH"
	# audioplay stops up to a second too early: end with 1.5 s of silence
	head -c 24000 /dev/zero
} > "$SOUND"
(
	timeout 60 audioplay "$SOUND" "$VOL"
	rm -f "$SOUND"
) > /dev/null 2>&1 < /dev/null &
json_ok

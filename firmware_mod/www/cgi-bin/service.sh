#!/bin/sh
# GET service.sh                       state of every service
# POST service.sh with name=&action=start|stop|enable|disable
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"
. "$SD/scripts/common_functions.sh"

SERVICES="rtsp recording timelapse auto-night-detection onvif-srvd mqtt-control mqtt-status mdns-responder lighttpd dropbear ftp-server telnet-server debug-on-osd sound-on-startup watchdog"

require_same_origin
read_request

if [ "$REQUEST_METHOD" != "POST" ]; then
	json_head
	printf '{"services":[\n'
	SEP=
	for s in $SERVICES; do
		running=no
		case "$("$SD/controlscripts/$s" status 2>/dev/null)" in
			*PID* | *enabled*) running=yes ;;
		esac
		autostart=no
		[ -f "$CONF/autostart/$s" ] && autostart=yes
		printf '%s{"name":"%s","running":"%s","autostart":"%s"}' "$SEP" "$s" "$running" "$autostart"
		SEP=',
'
	done
	printf '\n]}\n'
	exit 0
fi

NAME=$(param name)
is_one_of "$NAME" $SERVICES || json_fail "Unknown service"
ACTION=$(param action)
# stopping the web server from the web page would lock everyone out
[ "$NAME" = "lighttpd" ] && is_one_of "$ACTION" stop disable && json_fail "The web server cannot be turned off from here"

case "$ACTION" in
	start | stop)
		"$SD/controlscripts/$NAME" "$ACTION" > /dev/null 2>&1 < /dev/null
		;;
	enable)
		printf '#!/bin/sh\n/system/sdcard/controlscripts/%s\n' "$NAME" > "$CONF/autostart/$NAME"
		chmod +x "$CONF/autostart/$NAME"
		;;
	disable)
		rm -f "$CONF/autostart/$NAME"
		;;
	*)
		json_fail "Unknown action"
		;;
esac
json_ok

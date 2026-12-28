#!/bin/sh
# GET  fw_upgrade.sh?get=info       installed and newest version
# GET  fw_upgrade.sh?get=progress   what a running update is doing
# POST fw_upgrade.sh with action=check|install
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

VERSION=$(cat "$SD/www/version" 2>/dev/null)
LATEST=/tmp/update.latest
STATUS=/tmp/update.status

background() {
	"$SD/bin/busybox" nohup /bin/sh "$SD/autoupdate.sh" "$1" > /dev/null 2>&1 < /dev/null &
}

info() {
	json_head
	printf '{"error":"false","fw_version":"%s","latest_fw":"%s"}\n' "$(json_escape "$VERSION")" "$(json_escape "$(cat "$LATEST" 2>/dev/null || echo "$VERSION")")"
}

read_request
if [ "$REQUEST_METHOD" = "POST" ]; then
	require_same_origin
	case "$(param action)" in
		check)
			sh "$SD/autoupdate.sh" check > /dev/null 2>&1 < /dev/null || json_fail "$(cat /tmp/update.check)" "502 Bad Gateway"
			info
			;;
		install)
			[ -d /tmp/update.lock ] && json_fail "An update is already running" "409 Conflict"
			echo "Starting" > "$STATUS"
			background install
			json_ok
			;;
		*) json_fail "Unknown action" ;;
	esac
	exit 0
fi

case "$(param get)" in
	info)
		# Home Assistant asks every few hours: answer at once with what is known
		# and look again in the background, at most every 6 hours
		if [ -z "$(find /tmp/update.asked -mmin -360 2>/dev/null)" ]; then
			: > /tmp/update.asked
			background check
		fi
		info
		;;
	progress)
		NOW=$(cat "$STATUS" 2>/dev/null)
		# say so when nothing is running any more
		case "$NOW" in
			Failed* | Already* | Installed* | '') ;;
			*)
				if [ ! -d /tmp/update.lock ] && [ -z "$(find "$STATUS" -mmin -1 2>/dev/null)" ]; then
					NOW="Failed: the update stopped at \"$NOW\""
				fi
				;;
		esac
		json_head
		printf '{"error":"false","status":"%s"}\n' "$(json_escape "$NOW")"
		;;
	*) json_fail "Unknown request" ;;
esac

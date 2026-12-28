#!/bin/sh
# POST set_password.sh with password=&target=web|ssh (web: also username=)
# The password is never written to a log or sent back.
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_post
read_request
PASSWORD=$(param password)
TARGET=$(param target)
is_text "$PASSWORD" 64 && [ "${#PASSWORD}" -ge 8 ] || json_fail "Use 8 to 64 characters"

case "$TARGET" in
	web)
		NAME=$(param username) || NAME=$(web_user)
		[ -n "$NAME" ] && is_chars "$NAME" 'A-Za-z0-9._-' 32 || json_fail "The user name can have letters, digits, . _ - and up to 32 characters"
		HASH=$(printf '%s' "$NAME:all:$PASSWORD" | md5sum | cut -c 1-32)
		printf '%s:all:%s\n' "$NAME" "$HASH" > "$CONF/lighttpd.user"
		;;
	ssh)
		printf 'root:%s\n' "$PASSWORD" | chpasswd > /dev/null 2>&1 || json_fail "Could not change the SSH password" "500 Internal Server Error"
		;;
	*)
		json_fail "Unknown target"
		;;
esac
sync
json_ok

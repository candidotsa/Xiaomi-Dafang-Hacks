#!/bin/sh
# POST set_password.sh with password=&target=web|ssh
# The password is never written to a log or sent back.
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_post
read_request
PASSWORD=$(param password)
TARGET=$(param target)
is_text "$PASSWORD" 64 && [ "${#PASSWORD}" -ge 8 ] || json_fail "Use 8 to 64 characters"

case "$TARGET" in
	web)
		HASH=$(printf '%s' "root:all:$PASSWORD" | md5sum | cut -c 1-32)
		printf 'root:all:%s\n' "$HASH" > "$CONF/lighttpd.user"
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

#!/bin/sh
# GET fw_upgrade.sh?get=info. The camera never updates itself over the web.
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
[ "$(param get)" = "info" ] || json_fail "Updating from the web is disabled" "403 Forbidden"
VERSION=$(json_escape "$(cat "$SD/www/version" 2>/dev/null)")
json_head
printf '{"error":"false","fw_version":"%s","latest_fw":"%s"}\n' "$VERSION" "$VERSION"

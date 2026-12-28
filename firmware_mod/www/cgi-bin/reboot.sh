#!/bin/sh
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

require_same_origin
json_head
printf '{"error":"false"}\n'
sync
# give the answer time to leave the camera
(sleep 2; /sbin/reboot) > /dev/null 2>&1 &

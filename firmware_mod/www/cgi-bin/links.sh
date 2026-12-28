#!/bin/sh
# Stream and snapshot addresses. Passwords are never included.
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

IFACE=wlan0
[ -f /sys/class/net/wlan0/address ] || IFACE=eth0
IP=$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*inet \(addr:\)*\([0-9.]*\).*/\2/p' | head -n 1)
conf_init rtspserver.conf
PORT=$(conf_get "$CONF/rtspserver.conf" PORT)
is_uint "$PORT" || PORT=8554

json_head
printf '{\n'
printf '"high_res_stream":"rtsp://%s:%s/unicast",\n' "$IP" "$PORT"
printf '"low_res_snapshot":"http://%s/cgi-bin/snapshot.sh?res=low",\n' "$IP"
printf '"high_res_snapshot":"http://%s/cgi-bin/snapshot.sh?res=high"\n' "$IP"
printf '}\n'

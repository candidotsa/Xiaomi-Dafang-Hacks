#!/bin/sh
# GET logs.sh?name=system|startup|kernel|android|rtsp|processes|mounts
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
NAME=$(param name)
is_one_of "$NAME" system startup kernel android rtsp processes mounts || json_fail "Unknown log"

# passwords and tokens appear on some command lines and in logs that echo them
mask() {
	sed 's/ -P .*/ -P ****/; s/ -U .*/ -U ****/; /ftpput/s/ -p .*/ -p ****/; /smbclient/s/smbclient .*/smbclient ****/; s/Bearer [^"]*/Bearer ****/; s#://[^/@ ]*:[^/ ]*@#://****@#g'
}

printf 'Content-type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\n\r\n'
case "$NAME" in
	system) tail -n 100 /var/log/* | mask ;;
	startup) tail -n 300 "$SD/log/startup.log" | mask ;;
	kernel) dmesg | tail -n 300 ;;
	android) /system/bin/logcat -d 2>/dev/null | tail -n 300 ;;
	rtsp) tail -n 300 /tmp/v4l2rtspserver-master.log | mask ;;
	processes) ps | mask ;;
	mounts) mount | sed 's/pass\(word\)*=[^,)]*/password=****/g' ;;
esac 2>/dev/null

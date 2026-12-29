#!/bin/sh
# GET logs.sh?name=system|startup|reboot|watchdog|motion|wifi|kernel|android|rtsp|processes|mounts
# Fixed by AI (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
NAME=$(param name)
is_one_of "$NAME" system startup reboot watchdog motion wifi kernel android rtsp processes mounts || json_fail "Unknown log"

# passwords and tokens appear on some command lines and in logs that echo them
mask() {
	sed 's/ -P .*/ -P ****/; s/ -U .*/ -U ****/; /ftpput/s/ -p .*/ -p ****/; /smbclient/s/smbclient .*/smbclient ****/; s/Bearer [^"]*/Bearer ****/; s#://[^/@ ]*:[^/ ]*@#://****@#g'
}

printf 'Content-type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\n\r\n'
case "$NAME" in
	system)
		# the folder is /tmp: it also has programs and binary data
		for f in /var/log/*.log /var/log/messages /var/log/update.status /var/log/update.err; do
			[ -s "$f" ] || continue
			echo "==> $f <=="
			tail -n 100 "$f" | tr -d '\000-\010\013-\037' | mask
			echo
		done
		;;
	reboot) tail -n 200 "$SD/log/reboot.log" 2>/dev/null | mask ;;
	watchdog | wifi) tail -n 300 "$SD/log/$NAME.log" 2>/dev/null | mask ;;
	motion)
		# what the camera is using now, and what is in the settings
		echo "in use now: sensitivity $("$SD/bin/setconf" -g m) (-1 = off)"
		grep -E '^(motion_(detection|sensitivity|tracking|timeout)|tracking_step|region_of_interest|night_mode_event_delay|save_video|save_snapshot|max_video_days|max_snapshot_days|video_duration|video_use_rtsp)=' "$SD/config/motion.conf"
		echo
		tail -n 200 "$SD/log/motion.log" | mask
		;;
	startup) tail -n 300 "$SD/log/startup.log" | mask ;;
	kernel) dmesg | tail -n 300 ;;
	android) /system/bin/logcat -d 2>/dev/null | tail -n 300 ;;
	rtsp)
		VIDEO=$(conf_get "$SD/config/rtspserver.conf" PORT)
		echo "connected now, by port of the camera (${VIDEO:-8554} = video, 8555 = video and talk):"
		"$SD/bin/busybox" netstat -tn | awk -v v=":${VIDEO:-8554}" '
			$6 == "ESTABLISHED" && $5 !~ /127\.0\.0\.1:/ {
				p = $4; sub(/.*:/, ":", p); c = $5; sub(/:[0-9]+$/, "", c); sub(/^::ffff:/, "", c)
				if (p == v || p == ":8555") { print "  port " substr(p, 2) ": " c; n++ }
			}
			END { if (!n) print "  nobody" }'
		echo
		F="$SD/config/rtspserver.conf"
		LOGIN=$(conf_get "$F" USERNAME)
		[ "$LOGIN" ] && LOGIN="$LOGIN:$(conf_get "$F" USERPASSWORD)@"
		LD_LIBRARY_PATH="$SD/lib:/thirdlib:/system/lib" timeout -k 1 6 "$SD/bin/openRTSP" -a -t -d 2 "rtsp://${LOGIN}127.0.0.1:${VIDEO:-8554}/unicast" 2> /dev/null < /dev/null | head -c 64000 > /tmp/mic.raw
		echo "microphone now: $(conf_get "$F" AUDIOFORMAT), volume $(conf_get "$F" HWVOLUME), $(wc -c < /tmp/mic.raw) bytes in 2 seconds"
		# 16 bit samples, high byte first
		[ "$(conf_get "$F" AUDIOFORMAT)" = PCM ] && head -c 24000 /tmp/mic.raw | "$SD/bin/busybox" od -An -v -tu1 | awk '
			{ for (i = 1; i < NF; i += 2) { v = $i * 256 + $(i + 1); if (v > 32767) v -= 65536; if (v < 0) v = -v; if (v > top) top = v; sum += v; n++ } }
			END { if (n) printf "  loudest %d, average %d (of 32767; 0 is complete silence)\n", top, sum / n }'
		rm -f /tmp/mic.raw
		echo
		tail -n 300 /tmp/v4l2rtspserver-master.log | mask
		;;
	processes) ps | mask ;;
	mounts) mount | sed 's/pass\(word\)*=[^,)]*/password=****/g' ;;
esac 2>/dev/null

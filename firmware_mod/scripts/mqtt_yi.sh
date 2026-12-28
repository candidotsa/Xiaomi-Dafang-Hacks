#!/bin/sh
# Corrigido por IA (Claude): the MQTT topics of the Yi cameras, used by the
# Home Assistant yi_hack integration:
#   commands on <topic>/cmnd/camera/<name>, state on <topic>/stat/camera/<name>
# Sourced after mqtt.conf and common_functions.sh.

YI_NAMES="switch_on motion_detection local_record rotate sensitivity ir"
YI_MOTION_CONF=/system/sdcard/config/motion.conf
YI_RTSP_CONF=/system/sdcard/config/rtspserver.conf

yi_publish() {
	/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" ${MOSQUITTOOPTS} -r -t "$TOPIC/$1" -m "$2" < /dev/null
}

yi_on_off() {
	if [ "$1" = "ON" ]; then echo on; else echo off; fi
}

yi_state() {
	case "$1" in
	switch_on) yi_on_off "$(rtsp_server status)" ;;
	motion_detection) yi_on_off "$(motion_detection status)" ;;
	local_record) yi_on_off "$(motion_video status)" ;;
	rotate)
		if [ "$(/system/sdcard/bin/setconf -g f)" = "1" ]; then echo on; else echo off; fi
		;;
	sensitivity)
		case "$(get_config "$YI_MOTION_CONF" motion_sensitivity)" in
		0|1) echo low ;;
		3|4) echo high ;;
		*) echo medium ;;
		esac
		;;
	ir)
		if [ "$(auto_night_mode status)" = "ON" ]; then echo auto
		elif [ "$(night_mode status)" = "ON" ]; then echo on
		else echo off
		fi
		;;
	esac
}

yi_publish_state() {
	yi_publish "stat/camera/$1" "$(yi_state "$1")"
}

yi_publish_all() {
	for yi_name in $YI_NAMES; do
		yi_publish_state "$yi_name"
	done
}

# yi_set <name> <value>: anything not listed here is ignored
yi_set() {
	case "$1:$2" in
	switch_on:on|switch_on:yes) rtsp_server on ;;
	switch_on:off|switch_on:no) rtsp_server off ;;
	motion_detection:on|motion_detection:yes) motion_detection on ;;
	motion_detection:off|motion_detection:no) motion_detection off ;;
	local_record:on|local_record:yes) motion_video on ;;
	local_record:off|local_record:no) motion_video off ;;
	rotate:on|rotate:yes)
		/system/sdcard/bin/setconf -k f -v 1
		rewrite_config "$YI_RTSP_CONF" FLIP ON
		;;
	rotate:off|rotate:no)
		/system/sdcard/bin/setconf -k f -v 0
		rewrite_config "$YI_RTSP_CONF" FLIP OFF
		;;
	sensitivity:low|sensitivity:medium|sensitivity:high)
		case "$2" in
		low) yi_level=1 ;;
		medium) yi_level=2 ;;
		high) yi_level=3 ;;
		esac
		rewrite_config "$YI_MOTION_CONF" motion_sensitivity "$yi_level"
		if [ "$(motion_detection status)" = "ON" ]; then
			/system/sdcard/bin/setconf -k m -v "$yi_level"
		fi
		;;
	ir:auto) auto_night_mode on ;;
	ir:on) auto_night_mode off; night_mode on ;;
	ir:off) auto_night_mode off; night_mode off ;;
	*) return 1 ;;
	esac
	return 0
}

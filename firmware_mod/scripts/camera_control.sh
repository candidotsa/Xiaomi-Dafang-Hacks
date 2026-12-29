#!/bin/sh
# Fixed by AI (Claude): the camera actions shared by the web page and by
# MQTT. Every action is listed here; anything else is refused.
# Sourced after common_functions.sh and web_lib.sh.

# run_action <name>: returns 1 only for an unknown name, not for what the
# action itself returns (several helpers end in a test that is false)
run_action() {
	case "$1" in
		blue_led_on) blue_led on ;;
		blue_led_off) blue_led off ;;
		yellow_led_on) yellow_led on ;;
		yellow_led_off) yellow_led off ;;
		ir_led_on) ir_led on ;;
		ir_led_off) ir_led off ;;
		ir_cut_on) ir_cut on ;;
		ir_cut_off) ir_cut off ;;
		night_mode_on) night_mode on ;;
		night_mode_off) night_mode off ;;
		auto_night_mode_start) auto_night_mode on ;;
		auto_night_mode_stop) auto_night_mode off ;;
		motion_detection_on) motion_detection on ;;
		motion_detection_off) motion_detection off ;;
		motor_up) motor up ;;
		motor_down) motor down ;;
		motor_left) motor left ;;
		motor_right) motor right ;;
		motor_calibrate) motor reset_pos_count ;;
		calibrate_on_start_on) calibrate_on_start on ;;
		calibrate_on_start_off) calibrate_on_start off ;;
		rtsp_start) rtsp_server on ;;
		rtsp_stop) rtsp_server off ;;
		recording_start) recording on ;;
		recording_stop) recording off ;;
		timelapse_start) timelapse on ;;
		timelapse_stop) timelapse off ;;
		snapshot) snapshot ;;
		remount_sdcard) remount_sdcard ;;
		reboot) reboot_system ;;
		shutdown) /bin/sh /system/sdcard/scripts/reboot.sh halt ;;
		restart_services) restart_services & ;;
		# names kept from the old page, for automations that send them over MQTT
		flip-on) /system/sdcard/bin/setconf -k f -v 1 ;;
		flip-off) /system/sdcard/bin/setconf -k f -v 0 ;;
		toggle-rtsp-nightvision-on) /system/sdcard/bin/setconf -k n -v 1 ;;
		toggle-rtsp-nightvision-off) /system/sdcard/bin/setconf -k n -v 0 ;;
		motion_detection_led_on) motion_led on ;;
		motion_detection_led_off) motion_led off ;;
		motion_detection_snapshot_on) motion_snapshot on ;;
		motion_detection_snapshot_off) motion_snapshot off ;;
		motion_detection_video_on) motion_video on ;;
		motion_detection_video_off) motion_video off ;;
		motion_detection_mqtt_publish_on) motion_mqtt_publish on ;;
		motion_detection_mqtt_publish_off) motion_mqtt_publish off ;;
		motion_detection_mqtt_snapshot_on) motion_mqtt_snapshot on ;;
		motion_detection_mqtt_snapshot_off) motion_mqtt_snapshot off ;;
		motion_detection_mqtt_video_on) motion_mqtt_video on ;;
		motion_detection_mqtt_video_off) motion_mqtt_video off ;;
		*) return 1 ;;
	esac
	return 0
}

# Restart the video server when it is running, to apply new settings.
restart_rtsp_if_running() {
	if [ "$(rtsp_server status)" = "ON" ]; then
		rtsp_server off > /dev/null 2>&1
		sleep 1
		# once more if it does not stay on, instead of waiting for the watchdog
		for try in 1 2 3; do
			rtsp_server on > /dev/null 2>&1 3>&-
			sleep 3
			[ "$(rtsp_server status 2>/dev/null)" = "ON" ] && break
		done
	fi
}

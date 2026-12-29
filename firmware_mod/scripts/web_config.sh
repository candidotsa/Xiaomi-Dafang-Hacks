#!/bin/sh
# Fixed by AI (Claude): reading and saving of the settings used by
# www/cgi-bin/get_configs.sh and set_configs.sh. config_* prints JSON members,
# save_* validates each field of the request and stores only the valid ones.
# Sourced after web_lib.sh, common_functions.sh (and camera_control.sh to save).

field() {
	printf '"%s":"%s",\n' "$1" "$(json_escape "$2")"
}

# fields <file> <key>...
fields() {
	local file="$1" k
	shift
	for k in "$@"; do
		field "$k" "$(conf_get "$file" "$k")"
	done
}

# secret_field <file> <key>: only tells whether it is set
secret_field() {
	if [ -n "$(conf_get "$1" "$2")" ]; then field "$2_SET" yes; else field "$2_SET" no; fi
}

reject() {
	json_fail "Invalid value for $1"
}

# set_uint <file> <field and key> <min> <max>: only when the field was sent
set_uint() {
	local v
	v=$(param "$2") || return 0
	is_int_range "$v" "$3" "$4" || reject "$2"
	conf_set "$1" "$2" "$v"
}

# set_choice <file> <field and key> <allowed>...
set_choice() {
	local file="$1" key="$2" v
	shift 2
	v=$(param "$key") || return 0
	is_one_of "$v" "$@" || reject "$key"
	conf_set "$file" "$key" "$v"
}

# set_chars <file> <field and key> <bracket body> [max] ; empty is allowed
set_chars() {
	local v
	v=$(param "$2") || return 0
	is_chars "$v" "$3" "${4:-128}" || reject "$2"
	conf_set "$1" "$2" "$v"
}

# set_text <file> <field and key> [max] ; empty is allowed
set_text() {
	local v
	v=$(param "$2") || return 0
	is_text "$v" "${3:-128}" || reject "$2"
	conf_set "$1" "$2" "$v"
}

# set_secret: like set_text, but an empty value keeps the stored one and
# the field <key>_CLEAR=yes removes it
set_secret() {
	local v
	if [ "$(param "$2_CLEAR")" = "yes" ]; then
		conf_set "$1" "$2" ""
		return
	fi
	v=$(param "$2") || return 0
	[ -n "$v" ] || return 0
	is_text "$v" "${3:-128}" || reject "$2"
	conf_set "$1" "$2" "$v"
}

# ---- system ----------------------------------------------------------------

config_system() {
	conf_init rtspserver.conf
	local port
	port=$(conf_get "$CONF/rtspserver.conf" PORT)
	field RTSP_PORT "${port:-8554}"
	field HOSTNAME "$(hostname)"
	field WEB_USER "$(web_user)"
	field TIMEZONE "$(cat "$CONF/timezone.conf" 2>/dev/null)"
	# the services of yi-hack v4, yes or no
	. "$SD/scripts/services.sh"
	local n
	for n in $SERVICES; do field "$n" "$(service_state "$n")"; done
}

save_system() {
	local n v
	. "$SD/scripts/services.sh"
	for n in $SERVICES; do
		v=$(param "$n") || continue
		is_one_of "$v" yes no || reject "$n"
		# stopping the web server from the web page would lock everyone out
		[ "$n$v" = HTTPDno ] && json_fail "The web server cannot be turned off from here"
		[ "$(service_state "$n")" = "$v" ] && [ "$n" = HTTPD ] && continue
		service_set "$n" "$v"
		if [ "$v" = yes ]; then
			sleep 1
			[ "$(service_state "$n")" = yes ] || json_fail "The service did not start. See Logs." "500 Internal Server Error"
		fi
	done
}

# ---- mqtt ------------------------------------------------------------------

config_mqtt() {
	conf_init mqtt.conf
	local f="$CONF/mqtt.conf" location device
	location=$(conf_get "$f" LOCATION)
	device=$(conf_get "$f" DEVICE_NAME)
	fields "$f" HOST PORT USER LOCATION DEVICE_NAME AUTODISCOVERY_PREFIX STATUSINTERVAL LIGHT_SENSOR
	secret_field "$f" PASS
	# names and messages the Home Assistant yi_hack integration asks for
	field MQTT_PREFIX "${location:-myhome}/${device:-dafang}"
	field TOPIC_BIRTH_WILL status
	field TOPIC_MOTION motion_detection
	field TOPIC_MOTION_IMAGE motion_detection_image
	field BIRTH_MSG online
	field WILL_MSG offline
	field MOTION_START_MSG motion_start
	field MOTION_STOP_MSG motion_stop
}

save_mqtt() {
	conf_init mqtt.conf
	local f="$CONF/mqtt.conf" v
	set_chars "$f" HOST 'A-Za-z0-9._:-' 253
	set_uint "$f" PORT 1 65535
	set_text "$f" USER 128
	set_secret "$f" PASS 128
	set_chars "$f" LOCATION 'A-Za-z0-9_/-' 64
	set_chars "$f" DEVICE_NAME 'A-Za-z0-9_-' 64
	set_uint "$f" STATUSINTERVAL 30 3600
	set_choice "$f" LIGHT_SENSOR false hw virtual
	if v=$(param AUTODISCOVERY_PREFIX); then
		is_chars "$v" 'A-Za-z0-9_/-' 64 || reject AUTODISCOVERY_PREFIX
		if [ -n "$v" ]; then
			conf_set "$f" AUTODISCOVERY_PREFIX "$v"
		else
			sed -i '/^[[:space:]]*AUTODISCOVERY_PREFIX=/d' "$f"
		fi
	fi
	for s in mqtt-control mqtt-status; do
		if "$SD/controlscripts/$s" status 2>/dev/null | grep -q PID; then
			"$SD/controlscripts/$s" stop
			sleep 1
			"$SD/controlscripts/$s" start < /dev/null 3>&-
		fi
	done
}

# ---- video and audio -------------------------------------------------------

config_video() {
	conf_init rtspserver.conf
	local f="$CONF/rtspserver.conf"
	# not in configurations from before 2.2.0
	grep -q "^TALK=" "$f" || conf_set "$f" TALK OFF
	grep -q "^TALKVOLUME=" "$f" || conf_set "$f" TALKVOLUME 60
	fields "$f" CODEC RTSPOPTS BITRATE VIDEOFORMAT FRAMERATE_NUM PORT USERNAME FLIP \
		AUDIOFORMAT AUDIOINBR AUDIOOUTBR HWVOLUME SWVOLUME FILTER HIGHPASSFILTER AECFILTER TALK TALKVOLUME
	secret_field "$f" USERPASSWORD
}

save_video() {
	conf_init rtspserver.conf
	local f="$CONF/rtspserver.conf" v
	set_choice "$f" CODEC H264 MJPG
	if v=$(param RTSPOPTS); then
		is_one_of "$v" "" "-W640 -H360" "-W768 -H432" "-W960 -H540" "-W1280 -H720" "-W1600 -H900" "-W1920 -H1080" || reject RTSPOPTS
		conf_set "$f" RTSPOPTS "$v"
	fi
	set_uint "$f" BITRATE 100 20000
	set_uint "$f" VIDEOFORMAT 0 3
	set_uint "$f" FRAMERATE_NUM 1 30
	set_uint "$f" PORT 1024 65535
	# used unquoted on the video server command line: no spaces or symbols
	set_chars "$f" USERNAME 'A-Za-z0-9_.-' 32
	if [ "$(param USERPASSWORD_CLEAR)" = "yes" ]; then
		conf_set "$f" USERPASSWORD ""
	elif v=$(param USERPASSWORD) && [ -n "$v" ]; then
		is_chars "$v" 'A-Za-z0-9_.-' 32 || reject "USERPASSWORD (letters, digits, _ . - only)"
		conf_set "$f" USERPASSWORD "$v"
	fi
	set_choice "$f" FLIP ON OFF
	set_choice "$f" AUDIOFORMAT OFF OPUS MP3 PCM PCMU
	set_choice "$f" AUDIOINBR 8000 16000 24000 44100 48000
	set_choice "$f" AUDIOOUTBR 8000 16000 24000 44100 48000
	set_uint "$f" HWVOLUME -1 120
	set_uint "$f" SWVOLUME -1 1000
	set_uint "$f" FILTER 0 6
	set_choice "$f" HIGHPASSFILTER ON OFF true false
	set_choice "$f" AECFILTER ON OFF true false
	set_choice "$f" TALK ON OFF
	set_uint "$f" TALKVOLUME 0 100
	restart_rtsp_if_running
}

# ---- motion ----------------------------------------------------------------

MOTION_PLAIN="region_of_interest motion_sensitivity motion_indicator_color motion_timeout motion_detection motion_tracking tracking_step
motion_trigger_led publish_mqtt_message publish_mqtt_snapshot publish_mqtt_video night_mode_event_delay video_duration
video_use_rtsp save_snapshot max_snapshot_days save_video max_video_days
ftp_snapshot ftp_video ftp_host ftp_port ftp_username ftp_stills_dir ftp_videos_dir
smb_snapshot smb_video smb_share smb_username smb_stills_path smb_videos_path"

config_motion() {
	conf_init motion.conf
	local f="$CONF/motion.conf"
	# not in the settings of older versions
	[ -n "$(conf_get "$f" tracking_step)" ] || conf_set "$f" tracking_step 200
	fields "$f" $MOTION_PLAIN
	secret_field "$f" ftp_password
	secret_field "$f" smb_password
}

save_motion() {
	conf_init motion.conf
	local f="$CONF/motion.conf" k v before
	before=$(conf_get "$f" region_of_interest)$(conf_get "$f" motion_tracking)
	set_chars "$f" region_of_interest '0-9,' 32
	set_uint "$f" motion_sensitivity 0 4
	set_uint "$f" motion_indicator_color -1 7
	set_uint "$f" motion_timeout -1 100000
	set_choice "$f" motion_detection on off
	set_choice "$f" motion_tracking on off
	set_uint "$f" tracking_step 50 600
	for k in motion_trigger_led publish_mqtt_message publish_mqtt_snapshot publish_mqtt_video video_use_rtsp \
		save_snapshot save_video ftp_snapshot ftp_video smb_snapshot smb_video; do
		set_choice "$f" "$k" true false
	done
	set_uint "$f" night_mode_event_delay 0 3600
	set_uint "$f" video_duration 1 600
	set_uint "$f" max_snapshot_days 1 3650
	set_uint "$f" max_video_days 1 3650
	# these end up as unquoted command arguments in detectionOn.sh
	set_chars "$f" ftp_host 'A-Za-z0-9._:-' 253
	set_uint "$f" ftp_port 1 65535
	set_chars "$f" ftp_username 'A-Za-z0-9_.@+-' 64
	for k in ftp_stills_dir ftp_videos_dir smb_stills_path smb_videos_path; do
		set_chars "$f" "$k" 'A-Za-z0-9_./-' 128
	done
	set_chars "$f" smb_share 'A-Za-z0-9_./-' 128
	set_chars "$f" smb_username 'A-Za-z0-9_.@-' 64
	for k in ftp_password smb_password; do
		if v=$(param "$k") && [ -n "$v" ]; then
			is_chars "$v" 'A-Za-z0-9_.@+=,:/!%^-' 256 || reject "$k"
		fi
		set_secret "$f" "$k" 256
	done
	sh "$SD/controlscripts/configureMotion"
	# the video server only sets the regions when it starts, and following the
	# movement has its own four
	[ "$before" = "$(conf_get "$f" region_of_interest)$(conf_get "$f" motion_tracking)" ] || restart_rtsp_if_running
}

# ---- on screen text --------------------------------------------------------

config_osd() {
	local f="$CONF/osd.conf" font list=
	fields "$f" ENABLE_OSD DISPLAY_AXIS OSD COLOR SIZE POSY FIXEDW SPACE FONTNAME
	for font in "$SD"/fonts/*.ttf; do
		[ -f "$font" ] && list="$list${list:+;}${font##*/}"
	done
	field FONTS "$list"
	field FONT_DIR "$SD/fonts"
}

save_osd() {
	local f="$CONF/osd.conf" v
	set_choice "$f" ENABLE_OSD true false
	set_choice "$f" DISPLAY_AXIS true false
	set_text "$f" OSD 128
	set_uint "$f" COLOR 0 8
	set_uint "$f" SIZE 0 3
	set_uint "$f" POSY 0 1080
	set_uint "$f" FIXEDW 0 1
	set_uint "$f" SPACE -10 100
	if v=$(param FONTNAME); then
		if [ -n "$v" ]; then
			is_chars "${v##*/}" 'A-Za-z0-9_.-' 64 && [ -f "$SD/fonts/${v##*/}" ] || reject FONTNAME
			v="$SD/fonts/${v##*/}"
		fi
		conf_set "$f" FONTNAME "$v"
	fi
	if [ "$(conf_get "$f" ENABLE_OSD)" = "true" ]; then
		sh "$SD/controlscripts/configureOsd"
	else
		setconf -k o -v ""
	fi
}

# ---- network ---------------------------------------------------------------

# value of key inside wpa_supplicant.conf, without the quotes
wpa_value() {
	sed -n "s/^[[:space:]]*$1=\"\{0,1\}\(.*[^\"]\)\"\{0,1\}[[:space:]]*$/\1/p" "$CONF/wpa_supplicant.conf" 2>/dev/null | head -n 1
}

# wpa_store <key> <value>: the value is written between quotes
wpa_store() {
	local f="$CONF/wpa_supplicant.conf"
	KEY="$1" VAL="$2" awk '
		BEGIN { k = ENVIRON["KEY"] "="; l = "\t" k "\"" ENVIRON["VAL"] "\"" }
		{ s = $0; sub(/^[ \t]+/, "", s) }
		index(s, k) == 1 { if (!done) print l; done = 1; next }
		/^[ \t]*}/ && !done { print l; done = 1 }
		{ print }
	' "$f" > "$f.tmp" && cat "$f.tmp" > "$f"
	rm -f "$f.tmp"
}

config_network() {
	conf_init ssh.conf
	conf_init ntp_srv.conf
	field HOSTNAME "$(cat "$CONF/hostname.conf" 2>/dev/null || hostname)"
	field TIMEZONE "$(cat "$CONF/timezone.conf" 2>/dev/null)"
	field NTP_SERVER "$(cat "$CONF/ntp_srv.conf" 2>/dev/null)"
	field WIFI_SSID "$(wpa_value ssid)"
	field SSH_PORT "$(conf_get "$CONF/ssh.conf" ssh_port)"
	field SSH_PASSWORD "$(conf_get "$CONF/ssh.conf" ssh_password)"
	# one key per line in the text area
	printf '"SSH_KEY":"%s",\n' "$(sed 's/\\/\\\\/g;s/"/\\"/g;s/[[:cntrl:]]//g' "$SD/root/.ssh/authorized_keys" 2>/dev/null | awk '{ printf "%s%s", sep, $0; sep = "\\n" }')"
}

save_network() {
	local v psk line keys
	conf_init ssh.conf
	if v=$(param HOSTNAME) && [ -n "$v" ]; then
		is_chars "$v" 'A-Za-z0-9-' 63 || reject HOSTNAME
		printf '%s\n' "$v" > "$CONF/hostname.conf"
		hostname "$v"
		# <name>.local answers to the new name at once
		if "$SD/controlscripts/mdns-responder" status 2>/dev/null | grep -q PID; then
			"$SD/controlscripts/mdns-responder" stop
			sleep 1
			"$SD/controlscripts/mdns-responder" start 3>&-
		fi
	fi
	if v=$(param NTP_SERVER) && [ -n "$v" ]; then
		is_chars "$v" 'A-Za-z0-9.:-' 253 || reject NTP_SERVER
		printf '%s\n' "$v" > "$CONF/ntp_srv.conf"
		if "$SD/controlscripts/ntpd" status 2>/dev/null | grep -q PID; then
			"$SD/controlscripts/ntpd" stop
			"$SD/controlscripts/ntpd" start 3>&-
		fi
	fi
	if v=$(param TIMEZONE) && [ -n "$v" ]; then
		is_text "$v" 64 && cut -f 1 "$SD/www/json/timezones.tsv" | grep -qxF -- "$v" || reject TIMEZONE
		printf '%s\n' "$v" > "$CONF/timezone.conf"
		set_timezone
		# the clock on the image
		restart_rtsp_if_running
	fi
	v=$(param WIFI_SSID)
	psk=$(param WIFI_PASSWORD)
	# a wrong network name or password leaves the camera unreachable
	if [ -n "$psk" ]; then
		is_text "$v" 32 && [ -n "$v" ] || reject WIFI_SSID
		is_text "$psk" 63 && [ "${#psk}" -ge 8 ] || reject "WIFI_PASSWORD (8 to 63 characters)"
		conf_init wpa_supplicant.conf
		wpa_store ssid "$v"
		wpa_store psk "$psk"
	fi
	if v=$(param SSH_PORT); then
		is_int_range "$v" 1 65535 || reject SSH_PORT
		conf_set "$CONF/ssh.conf" ssh_port "$v"
	fi
	if v=$(param SSH_PASSWORD); then
		is_one_of "$v" on off || reject SSH_PASSWORD
		conf_set "$CONF/ssh.conf" ssh_password "$v"
	fi
	if [ "$(param SSH_PORT)$(param SSH_PASSWORD)" ] && "$SD/controlscripts/dropbear" status 2>/dev/null | grep -q PID; then
		"$SD/controlscripts/dropbear" stop
		sleep 1
		"$SD/controlscripts/dropbear" start < /dev/null 3>&-
	fi
	if v=$(param SSH_KEY); then
		keys=$(printf '%s' "$v" | tr -d '\r')
		set -f
		while IFS= read -r line; do
			case "$line" in
				'') ;;
				"ssh-rsa "* | "ssh-ed25519 "* | "ecdsa-sha2-"*) is_text "$line" 1024 || reject SSH_KEY ;;
				*) reject SSH_KEY ;;
			esac
		done <<-KEYS
			$keys
		KEYS
		set +f
		mkdir -p "$SD/root/.ssh"
		printf '%s\n' "$keys" > "$SD/root/.ssh/authorized_keys"
		chmod 600 "$SD/root/.ssh/authorized_keys"
	fi
}

# ---- card ------------------------------------------------------------------

config_storage() {
	conf_init storage.conf
	fields "$CONF/storage.conf" FREE_SPACE
}

# scripts/housekeeping.sh reads it the next time that it runs
save_storage() {
	conf_init storage.conf
	set_uint "$CONF/storage.conf" FREE_SPACE 1 50
}

# ---- timelapse -------------------------------------------------------------

config_timelapse() {
	conf_init timelapse.conf
	fields "$CONF/timelapse.conf" TIMELAPSE_INTERVAL TIMELAPSE_DURATION
}

save_timelapse() {
	conf_init timelapse.conf
	local f="$CONF/timelapse.conf" v
	if v=$(param TIMELAPSE_INTERVAL); then
		is_decimal "$v" || reject TIMELAPSE_INTERVAL
		conf_set "$f" TIMELAPSE_INTERVAL "$v"
	fi
	set_uint "$f" TIMELAPSE_DURATION 0 100000
	if [ "$(timelapse status)" = "ON" ]; then
		timelapse off
		timelapse on < /dev/null 3>&-
	fi
}

# ---- night mode ------------------------------------------------------------

config_night() {
	conf_init autonight.conf
	fields "$CONF/autonight.conf" autonight_mode sw_parameters hw_parameters ir_led_off
	field AVG "$(conf_get "$CONF/ldr-average.conf" AVG)"
}

save_night() {
	conf_init autonight.conf
	local f="$CONF/autonight.conf"
	set_choice "$f" autonight_mode sw hw
	set_chars "$f" sw_parameters 'A-Za-z0-9 ,._-' 128
	set_chars "$f" hw_parameters 'A-Za-z0-9 ,._-' 128
	set_choice "$f" ir_led_off true false
	set_uint "$CONF/ldr-average.conf" AVG 1 100
	if [ "$(auto_night_mode status)" = "ON" ]; then
		auto_night_mode off
		auto_night_mode on 3>&-
	fi
}

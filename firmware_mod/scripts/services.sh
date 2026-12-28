#!/bin/sh
# Fixed by AI (Claude): the services of yi-hack v4, with the names it uses in
# system.conf. Turning one on starts it now and at every boot. Sourced after
# web_lib.sh.
#
# Other programs (watchdog, mDNS) start by themselves and are not listed; night
# mode, recording and timelapse are camera functions (www/cgi-bin/state.sh).

SERVICES="HTTPD TELNETD SSHD FTPD NTPD MQTT RTSP"

# the control scripts behind a service; the first one tells the state
service_scripts() {
	case "$1" in
		HTTPD) echo lighttpd ;;
		TELNETD) echo telnet-server ;;
		SSHD) echo dropbear ;;
		FTPD) echo ftp-server ;;
		NTPD) echo ntpd ;;
		MQTT) echo mqtt-control mqtt-status ;;
		RTSP) echo rtsp ;;
	esac
}

service_state() {
	local first
	first=$(service_scripts "$1")
	case "$("$SD/controlscripts/${first%% *}" status 2>/dev/null)" in
		*PID*) echo yes ;;
		*) echo no ;;
	esac
}

# service_set <name> yes|no
service_set() {
	local s
	[ "$1" = MQTT ] && conf_init mqtt.conf
	for s in $(service_scripts "$1"); do
		if [ "$2" = yes ]; then
			if [ "$1" = NTPD ]; then
				rm -f "$CONF/ntpd.disabled"
			else
				printf '#!/bin/sh\n/system/sdcard/controlscripts/%s\n' "$s" > "$CONF/autostart/$s"
				chmod +x "$CONF/autostart/$s"
			fi
			"$SD/controlscripts/$s" start > /dev/null 2>&1 < /dev/null 3>&-
		else
			# NTPD is started by run.sh and not from the autostart folder
			if [ "$1" = NTPD ]; then : > "$CONF/ntpd.disabled"; else rm -f "$CONF/autostart/$s"; fi
			"$SD/controlscripts/$s" stop > /dev/null 2>&1 < /dev/null 3>&-
		fi
	done
}

#!/bin/sh
# Fixed by AI (Claude): brings the network back when it stops answering.
# The watchdog calls it every minute. After 3 minutes without the router the
# Wi-Fi starts again; after 10, the camera does. If that does not help, the next
# restarts wait 1 hour, and then 6 hours each (the router may just be off).
# To turn it off: netwatch=off in config/wifi.conf.

SD=/system/sdcard
B=$SD/bin/busybox
IFACE=wlan0
STATE=/run/netwatch
RESTARTS=$SD/log/netwatch.count   # on the card: has to survive the restart

say() { echo "$($B date) $*" >> $SD/log/watchdog.log; }

[ -f $SD/config/usb_eth_driver.conf ] && exit 0
[ -s $SD/config/wpa_supplicant.conf ] || exit 0
$B grep -q '^netwatch=off' $SD/config/wifi.conf 2>/dev/null && exit 0
[ -d /tmp/update.lock ] && exit 0

router() {
	$B ip route 2>/dev/null | $B awk -v i=$IFACE '$1 == "default" && $0 ~ i { print $3; exit }'
}

# The router may ignore ping, but to send it one the system first has to get its
# hardware address, and every router answers that
is_online() {
	GW=$(router)
	if [ -z "$GW" ]; then
		# a network without a router: having an address is all there is to check
		$B pidof hostapd > /dev/null && return 1
		$B ip -4 addr show dev $IFACE 2>/dev/null | $B grep -q 'inet '
		return
	fi
	$B arp -i $IFACE -d "$GW" > /dev/null 2>&1
	$B ping -c 3 -W 2 "$GW" > /dev/null 2>&1 && return 0
	in_arp "$GW"
}

# somebody answers: any address, or the one given
in_arp() {
	$B awk -v i=$IFACE -v ip="$1" '$6 == i && $3 == "0x2" && (ip == "" || $1 == ip) { found = 1 } END { exit !found }' /proc/net/arp
}

# the camera's own network, with somebody on it setting it up
has_guest() {
	$B pidof hostapd > /dev/null || return 1
	in_arp
}

FAILED=$($B cat $STATE 2>/dev/null)
if is_online; then
	[ "${FAILED:-0}" -ge 3 ] && say "The network is back"
	echo 0 > $STATE
	$B rm -f $RESTARTS
	exit 0
fi
has_guest && exit 0

FAILED=$((${FAILED:-0} + 1))
echo $FAILED > $STATE

COUNT=$($B cat $RESTARTS 2>/dev/null)
case "$COUNT" in
	'' | *[!0-9]*) COUNT=0; LIMIT=10 ;;
	0) LIMIT=10 ;;
	1) LIMIT=60 ;;
	*) LIMIT=360 ;;
esac

if [ $FAILED -ge $LIMIT ]; then
	echo $((COUNT + 1)) > $RESTARTS
	say "No network for $FAILED minutes, restarting the camera"
	/bin/sh $SD/scripts/reboot.sh reboot
elif [ $FAILED -eq 3 ] && ! $B pidof hostapd > /dev/null; then
	say "No answer from the router for 3 minutes, starting the Wi-Fi again"
	/bin/sh $SD/scripts/wifi.sh restart > /dev/null 2>&1 < /dev/null
fi
exit 0

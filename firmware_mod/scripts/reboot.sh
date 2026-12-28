#!/bin/sh
# Fixed by AI (Claude): restarts (or halts) the camera with the SD card at rest.
#
#   reboot.sh reboot|halt
#
# A restart does not cut the power of the card. A card that keeps its old state
# may stop answering, and the camera then starts the original firmware (fast
# blinking orange light) until it is unplugged. So: stop everything that uses the
# card, take it out of use, turn it off and on, and only then restart. Runs from
# memory, because the card is gone at the end.
#
# GPIO 48 is the power switch of the slot, on when low (SD_able_gpio in the boot
# loader, information/bootlog.md; the thingino project uses it the same way for
# the Wyze Cam Pan, which is the same camera). GPIO 32-37 are the lines of the
# card: high, they would go on feeding it.

SD=/system/sdcard
DIR=/tmp/reboot
B=$DIR/busybox

if [ "$2" != from-memory ]; then
	mkdir -p $DIR
	mkdir $DIR/lock 2>/dev/null || { echo "Already on its way"; exit 0; }
	cp $SD/bin/busybox $SD/bin/fsck.fat $SD/scripts/reboot.sh $DIR/ || exec /sbin/reboot
	cd /
	$B setsid $B sh $DIR/reboot.sh "$1" from-memory > $DIR/log 2>&1 < /dev/null &
	exit 0
fi

HOW=reboot
[ "$1" = halt ] && HOW=halt

GPIO=/sys/class/gpio
POWER=48
LINES="32 33 34 35 36 37"

pin() { # pin number in|low|high
	[ -d $GPIO/gpio$1 ] || echo "$1" > $GPIO/export
	echo "$2" > $GPIO/gpio$1/direction
}

restart_now() {
	# at once: an ordinary restart first talks to the card, which is off
	echo b > /proc/sysrq-trigger
	$B sleep 5
	$B reboot -f
}

# Repairs what cutting the power left wrong. Only a FAT card that nobody uses.
check_card() {
	[ -b "$DEV" ] || return
	: > $DIR/checking
	$B timeout 300 $DIR/fsck.fat -a $DEV > $DIR/check 2>&1
	RESULT=$?
	case $RESULT in
		0) RESULT="no errors" ;;
		1) RESULT="errors found and repaired" ;;
		*) RESULT="could not be checked or repaired ($RESULT)" ;;
	esac
	echo "Card: $RESULT"
	if $B mount -t vfat $DEV $SD; then
		{ echo "card check: $RESULT"; $B tail -n 5 $DIR/check; } >> $SD/log/reboot.log
		# pieces of files that it recovered: the oldest thing to delete when the card is full
		for f in $SD/FSCK*.REC; do
			[ -f "$f" ] || continue
			$B mkdir -p $SD/DCIM/Recovered
			$B mv -f "$f" "$SD/DCIM/Recovered/$($B date +%Y%m%d%H%M%S)-${f##*/}"
		done
		$B sync
		$B umount $SD || $B mount -o remount,ro $SD
	fi
	$B rm -f $DIR/checking
}

# whatever happens below, restart. The check of the card may take up to 5 minutes
(
	$B sleep 75
	n=0
	while [ -f $DIR/checking ] && [ $n -lt 35 ]; do $B sleep 10; n=$((n + 1)); done
	if [ $HOW = halt ]; then $B halt -f; else restart_now; fi
) &

$B sleep 2 # time for the web page to get its answer
$SD/controlscripts/watchdog stop
for s in recording timelapse auto-night-detection mqtt-control mqtt-status rtsp ntpd ftp-server lighttpd; do
	$SD/controlscripts/$s stop
done
# for the Logs page: what the slot looked like, if it goes wrong
{
	echo "== $($B date) $HOW, firmware $($B cat $SD/www/version)"
	# port B: bit 16 is the power switch (0: on), bit 27 the card detection
	echo "port B: level $($B devmem 0x10010100) function $($B devmem 0x10010120) $($B devmem 0x10010130) $($B devmem 0x10010140)"
	$B dmesg | $B grep -iE "mmc|msc" | $B tail -n 15
} >> $SD/log/reboot.log 2>&1
$B tail -n 200 $SD/log/reboot.log > $DIR/reboot.log && $B cat $DIR/reboot.log > $SD/log/reboot.log
$B sync
$B swapoff -a
for s in /dev/zram0 $SD/swapfile; do $B swapoff $s; done

# parts of the card that stand in for parts of the system
for m in /etc /root /bin/busybox; do $B umount -l $m; done
# every program but init and this session
$B killall5 -TERM
$B sleep 2
$B killall5 -KILL
$B sleep 1
DEV=$($B awk -v d=$SD '$2 == d && $3 == "vfat" { print $1 }' /proc/mounts)
if $B umount $SD; then
	echo "The card is out of use"
	check_card
elif $B mount -o remount,ro $SD; then echo "The card is read only"
else $B umount -l $SD
fi
$B sync
# a card may go on writing by itself for a moment after the last command
$B sleep 3

if [ $HOW = halt ]; then
	$B halt
	$B sleep 15
	$B halt -f
	exit
fi

echo "Turning the card off"
pin $POWER high
for p in $LINES; do pin $p low; done
$B sleep 4
for p in $LINES; do pin $p in; done
pin $POWER low
echo "The card is on again"
$B sleep 1
restart_now

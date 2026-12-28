#!/bin/sh
# Fixed by AI (Claude): restarts (or halts) the camera with the SD card at rest.
#
#   reboot.sh reboot|halt
#
# The slot of the Dafang cannot turn the card off, so a restart does not reset
# it. A card that was still working stops answering until the power is cut, and
# the camera then starts the original firmware (fast blinking orange light).
# So: stop everything that uses the card, take it out of use, and only then
# restart. Runs from memory, because the card is gone at the end.

SD=/system/sdcard
DIR=/tmp/reboot
B=$DIR/busybox

if [ "$2" != from-memory ]; then
	mkdir -p $DIR
	cp $SD/bin/busybox $SD/scripts/reboot.sh $DIR/ || exec /sbin/reboot
	cd /
	$B setsid $B sh $DIR/reboot.sh "$1" from-memory > $DIR/log 2>&1 < /dev/null &
	exit 0
fi

HOW=reboot
[ "$1" = halt ] && HOW=halt

# whatever happens below, restart
( $B sleep 60; $B $HOW -f ) &

$B sleep 2 # time for the web page to get its answer
$SD/controlscripts/watchdog stop
for s in recording timelapse auto-night-detection mqtt-control mqtt-status rtsp ntpd ftp-server lighttpd; do
	$SD/controlscripts/$s stop
done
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
if $B umount $SD; then echo "The card is out of use"
elif $B mount -o remount,ro $SD; then echo "The card is read only"
else $B umount -l $SD
fi
$B sync
# a card may go on writing by itself for a moment after the last command
$B sleep 3

$B $HOW
$B sleep 15
$B $HOW -f

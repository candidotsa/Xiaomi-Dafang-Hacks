#!/bin/sh
# Fixed by AI (Claude): keeps the card from filling up. The watchdog calls it
# every 10 minutes. When less than FREE_SPACE percent of the card is free
# (config/storage.conf, 5 if it is not there), it deletes the oldest recordings,
# pictures and timelapses, and nothing else. It also cuts the logs, which only
# grow.

SD=/system/sdcard
B=$SD/bin/busybox
MEDIA=$SD/DCIM

free_kb() { $B df -k $SD | $B awk 'END { print $(NF - 2) }'; }
size_kb() { $B df -k $SD | $B awk 'END { print $(NF - 4) }'; }

for f in $SD/log/*.log /tmp/v4l2rtspserver-master.log /tmp/lighttpd-error.log /tmp/lighttpd-cgi-stderr.log; do
	[ -f "$f" ] || continue
	if [ "$($B stat -c %s "$f")" -gt 262144 ]; then
		# same file, because its program may have it open
		$B tail -c 131072 "$f" > /tmp/log.cut && $B cat /tmp/log.cut > "$f"
		$B rm -f /tmp/log.cut
	fi
done

# recording all the time: the limit of days of the Motion page
if [ -f /run/recorder.block ]; then
	DAYS=$($B sed -n 's/^max_video_days=\([0-9]*\).*/\1/p' $SD/config/motion.conf | $B tail -n 1)
	VIDEOS=$MEDIA/Motion/Videos
	case "$DAYS" in '' | 0) ;; *)
		$B ls $VIDEOS | $B grep '^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$' | $B sort -r | $B tail -n +$((DAYS + 1)) | while read -r day; do
			$B rm -rf "$VIDEOS/$day"
		done ;;
	esac
fi

SIZE=$(size_kb)
FREE=$(free_kb)
case "$SIZE$FREE" in '' | *[!0-9]*) exit 1 ;; esac
KEEP=$($B sed -n 's/^FREE_SPACE=//p' $SD/config/storage.conf 2>/dev/null | $B tail -n 1)
case "$KEEP" in [1-9] | [1-4][0-9] | 50) ;; *) KEEP=5 ;; esac
MIN=$((SIZE / 100 * KEEP))

if [ $FREE -ge $MIN ] || [ ! -d $MEDIA ]; then exit 0; fi

# some room to spare, so that this does not run every time
GOAL=$((MIN + SIZE / 50))
LIST=/tmp/housekeeping.list
COUNT=0
# the files of the last 5 minutes may still be open
$B find $MEDIA -type f -mmin +5 -exec $B stat -c '%Y %n' {} + 2>/dev/null | $B sort -n | $B head -n 2000 > $LIST
while read -r when file; do
	case "$file" in $MEDIA/?*) ;; *) continue ;; esac
	$B rm -f "$file"
	COUNT=$((COUNT + 1))
	if [ $((COUNT % 10)) -eq 0 ] && [ "$(free_kb)" -ge $GOAL ]; then break; fi
done < $LIST
$B rm -f $LIST
# the folders of days that are now empty
$B find $MEDIA -mindepth 2 -depth -type d -empty -exec $B rmdir {} + 2>/dev/null
$B sync
echo "$($B date) less than $KEEP% of the card free ($((FREE / 1024)) MB): deleted the $COUNT oldest files, now $(($(free_kb) / 1024)) MB free" >> $SD/log/watchdog.log

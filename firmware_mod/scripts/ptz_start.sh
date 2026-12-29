#!/bin/sh
# Fixed by AI (Claude): Live > Movement > "Calibrate on start". run.sh starts it
# in the background when config/ptz_calibrate exists. The camera turns to its
# ends to find where it is, and then goes to the "home" position.

SD=/system/sdcard
B=$SD/bin/busybox
RUNNING=/run/ptz_calibrating

say() { echo "Motors: $*" >> $SD/log/startup.log; }

# the older way of doing the same
if [ -f $SD/config/userscripts/startup/calibratePTZ.sh ]; then
	say "calibration left to config/userscripts/startup/calibratePTZ.sh"
	exit 0
fi

# while this file exists, detectionOn.sh and detectionTracking.sh do nothing
: > $RUNNING
trap '$B rm -f $RUNNING' EXIT
# stop caring about it if a motor never gets to its end
( $B sleep 200; $B rm -f $RUNNING ) > /dev/null 2>&1 &
GUARD=$!

say "calibrating"
$SD/bin/motor.bin -d v > /dev/null 2>&1
$SD/scripts/PTZpresets.sh preset home > /dev/null 2>&1
say "finished, at $($SD/bin/motor.bin -d s 2>/dev/null | $B head -n 2 | $B tr '\n' ' ')"
# the motion detection needs a moment to see a still picture again
$B sleep 5
kill $GUARD 2>/dev/null
exit 0

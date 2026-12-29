#!/bin/sh

# Script to calculate the camera movement
# The screen is split as shown below
# (1,2,3,4 are the arguments of the script)
#
#	+--------------------------------------+
#	|                    |                 |
#	|          1         |      2          |
#	|                    |                 |
#	+--------------------------------------+
#	|                    |                 |
#	|          3         |      4          |
#	|                    |                 |
#	+--------------------------------------+

# Fixed by AI (Claude): the camera is turning by itself to calibrate the motors
[ -f /run/ptz_calibrating ] && exit 0
# The picture that was waiting while the camera turned shows its own movement
MOVED=/run/tracking_moved
if [ $# -ne 0 ] && [ -f $MOVED ]; then
	rm -f $MOVED
	exit 0
fi

FILECAMERAPOS=/system/sdcard/config/cameraposition

backtoOrigin() {
	. /system/sdcard/scripts/common_functions.sh

	if [ -f ${FILECAMERAPOS} ]; then
		# Get values in saved config file
		origin_x_axis=`grep "x:" ${FILECAMERAPOS} | sed "s/x: //"`
		origin_y_axis=`grep "y:" ${FILECAMERAPOS} | sed "s/y: //"`
	else
		# Fixed by AI (Claude): it saved where the camera was after following
		# the movement, and did not turn
		/system/sdcard/scripts/PTZpresets.sh preset home
		return
	fi

	# return to origin for both axis
	/system/sdcard/scripts/PTZpresets.sh $origin_x_axis $origin_y_axis
}

#################### Start ###

# If no argument that's mean the camera need to return to its original position
if [ $# -eq 0 ]; then
	backtoOrigin
	exit 0
fi

# Display the areas ...
echo $1 $2
echo $3 $4

# Sum all the parameters, that gives the number of region detected
# Only 2 are supported
if [ $((${1} + ${2} + ${3} +${4})) -gt 2 ]; then
	echo "no move: more than 2 detected regions"
	exit 0
fi

UP=0
DOWN=0
RIGHT=0
LEFT=0

# Calculate the movement
if  [ "${1}" == "1" ] || [ "${2}" == "1" ]; then
	UP=1
fi

if [ "${3}" == "1" ] || [ "${4}" == "1" ]; then
	DOWN=1
fi

if [ "${2}" == "1" ] || [ "${4}" == "1" ]; then
	RIGHT=1
fi

if [ "${1}" == "1" ] || [ "${3}" == "1" ]; then
	LEFT=1
fi

# Sanity checks
if [ ${UP} != 0 ] && [ ${DOWN} != 0 ]; then
	echo "no move vertically: up and down at the same time"
	UP=0
	DOWN=0
fi

if [ ${RIGHT} != 0 ] && [ ${LEFT} != 0 ]; then
	echo "no move horizontally: right and left at the same time"
	RIGHT=0
	LEFT=0
fi

[ $((UP + DOWN + RIGHT + LEFT)) -eq 0 ] && exit 0

# Do the actual movement. The video server waits for it, so nothing here that is
# not needed: common_functions.sh alone takes longer than the turn.
SD=/system/sdcard
STEPS=$(sed -n 's/^tracking_step=//p' $SD/config/motion.conf | tail -n 1)
case "$STEPS" in [1-9][0-9] | [1-9][0-9][0-9]) ;; *) STEPS=200 ;; esac

# turn <direction> <steps>: the motor needs 1.3 ms for each step
turn() {
	$SD/bin/motor -d "$1" -s "$2" > /dev/null 2>&1
	$SD/bin/busybox sleep "$(awk -v s="$2" 'BEGIN { print s * 1.3 / 1000 }')"
}

[ ${RIGHT} = 1 ] && turn r "$STEPS"
[ ${LEFT} = 1 ] && turn l "$STEPS"
# the picture is lower than it is wide, and so are its parts
[ ${UP} = 1 ] && turn u $((STEPS / 2))
[ ${DOWN} = 1 ] && turn d $((STEPS / 2))

if grep -q '^DISPLAY_AXIS=.*true' $SD/config/osd.conf 2>/dev/null; then
	. $SD/scripts/common_functions.sh
	update_axis > /dev/null 2>&1
fi
# a moment for the picture to be still again
$SD/bin/busybox sleep 0.4
: > $MOVED

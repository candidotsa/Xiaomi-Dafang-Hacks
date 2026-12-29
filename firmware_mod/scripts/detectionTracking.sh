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

# Do the actual movement. The video server waits for it.
. /system/sdcard/scripts/common_functions.sh
STEPS=$STEP
(
	if [ ${UP} == 1 ]; then
		motor up ${STEPS}
	fi

	if [ ${DOWN} == 1 ]; then
		motor down ${STEPS}
	fi

	if [ ${RIGHT} == 1 ]; then
		motor right ${STEPS}
	fi

	if [ ${LEFT} == 1 ]; then
		motor left $STEPS
	fi
) > /dev/null 2>&1
# a moment for the picture to be still again
/system/sdcard/bin/busybox sleep 0.7
: > $MOVED

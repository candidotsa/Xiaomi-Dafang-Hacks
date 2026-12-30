#!/bin/sh
# Fixed by AI (Claude): what was done about each movement, for the Logs page
motion_log () {
	echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> /system/sdcard/log/motion.log
}

# Source your custom motion configurations
. /system/sdcard/config/motion.conf
# Fixed by AI (Claude): the video server waits for this script before it looks at
# the picture again. When the camera follows the movement, that was one turn per
# video. Now the rest runs in the background, one at a time.
if [ "$motion_tracking" = on ] && [ "$1" != background ]; then
	read -r running 2>/dev/null < /run/detectionOn.pid && kill -0 "$running" 2>/dev/null && exit 0
	/bin/sh /system/sdcard/scripts/detectionOn.sh background > /dev/null 2>&1 < /dev/null &
	echo "$!" > /run/detectionOn.pid
	exit 0
fi
[ "$1" = background ] && trap 'rm -f /run/detectionOn.pid' EXIT
# in the background the server calls again at once: not one line in the log for each
MODE=$1
ignored () {
	motion_log "movement ignored: $*"
	[ "$MODE" = background ] && sleep 5
	exit 0
}
# the camera is turning by itself to calibrate the motors
[ -f /run/ptz_calibrating ] && ignored "the motors are being calibrated"
. /system/sdcard/scripts/common_functions.sh
. /system/sdcard/config/rtspserver.conf

debug_msg () {
	if [ "$debug_msg_enable" = true ]; then
		echo "DEBUG: $*" 1>&2
	fi
}

# Fixed by AI (Claude): keeps the newest days. It goes by the name of the
# folders, because the one that was just made is not always the last by date, and
# a limit of 1 deleted it before the first video of the day got there.
keep_days () {
	case "$2" in '' | 0 | *[!0-9]*) return ;; esac
	ls "$1" | grep '^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$' | sort -r | tail -n +$(($2 + 1)) | while read -r day; do
		rm -rf "${1:?}/$day"
	done
}

send_snapshot() {

	# Publish a mqtt message
	if [ "$publish_mqtt_message" = true -o "$publish_mqtt_snapshot" = true ] ; then
		(
		. /system/sdcard/config/mqtt.conf

		if [ "$publish_mqtt_message" = true ] ; then
			debug_msg "Send MQTT message"
			/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" -t "$TOPIC"/motion $MOSQUITTOOPTS $MOSQUITTOPUBOPTS -m "ON"
			# Fixed by AI (Claude): the same for the yi_hack integration
			/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" -t "$TOPIC"/motion_detection $MOSQUITTOOPTS -m "motion_start"
		fi

		if [ "$publish_mqtt_snapshot" = true ] ; then
			debug_msg "Send MQTT snapshot"
			# Fixed by AI (Claude): not jpegtran -scale, nothing can open its files
			cp "$snapshot_tempfile" "$snapshot_tempfile-s"
			/system/sdcard/bin/jpegoptim -m 70 "$snapshot_tempfile-s"
			/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" -t "$TOPIC"/motion/snapshot/image $MOSQUITTOOPTS $MOSQUITTOPUBOPTS -f "$snapshot_tempfile-s"
			/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" -t "$TOPIC"/motion_detection_image $MOSQUITTOOPTS $MOSQUITTOPUBOPTS -f "$snapshot_tempfile-s"
			rm "$snapshot_tempfile-s"
		fi
		) &
	fi

	# Save FTP snapshot
	if [ "$ftp_snapshot" = true ]; then
		(
		ftpput_cmd="/system/sdcard/bin/busybox ftpput"
		if [ "$ftp_username" != "" ]; then
			ftpput_cmd="$ftpput_cmd -u $ftp_username"
		fi
		if [ "$ftp_password" != "" ]; then
			ftpput_cmd="$ftpput_cmd -p $ftp_password"
		fi
		if [ "$ftp_port" != "" ]; then
			ftpput_cmd="$ftpput_cmd -P $ftp_port"
		fi
		ftpput_cmd="$ftpput_cmd $ftp_host"

		debug_msg "Sending FTP snapshot to ftp://$ftp_host/$ftp_stills_dir/$filename.jpg"
		$ftpput_cmd "$ftp_stills_dir/$filename.jpg" "$snapshot_tempfile"

		) &
	fi

	# Save a snapshot
	if [ "$save_snapshot" = true ] ; then
		(
		debug_msg "Save snapshot to $save_snapshot_dir/$groupname/$filename.jpg"

		if [ ! -d "$save_snapshot_dir/$groupname" ]; then
			mkdir -p "$save_snapshot_dir/$groupname"
			chmod "$save_dirs_attr" "$save_snapshot_dir/$groupname"
		fi

		# Limit the number of snapshots
		keep_days "$save_snapshot_dir" "$max_snapshot_days"

		chmod "$save_files_attr" "$snapshot_tempfile"
		cp "$snapshot_tempfile" "$save_snapshot_dir/$groupname/$filename.jpg"
		) &
	fi

	# Save SMB snapshot
	if [ "$smb_snapshot" = true ]; then
		(
		smbclient_cmd="/system/bin/smbclient $smb_share"
		if [ "$smb_password" != "" ]; then
			smbclient_cmd="$smbclient_cmd $smb_password"
		else
			smbclient_cmd="$smbclient_cmd -N"
		fi
		if [ "$smb_username" != "" ]; then
			smbclient_cmd="$smbclient_cmd -U $smb_username"
		fi

		debug_msg "Saving SMB snapshot to $smb_share/$smb_stills_path"
		snapshot_tempfilename=${snapshot_tempfile:5}
		$smbclient_cmd -D "$smb_stills_path" -c "lcd /tmp; mkdir $groupname; cd $groupname; put $snapshot_tempfilename; rename $snapshot_tempfilename $filename.jpg"
		) &
	fi

	# Wait for all background jobs to finish before existing
	debug_msg "Waiting for background jobs to end in send_snapshot function:"
	for jobpid in $(jobs -p); do
		wait "$jobpid"
		debug_msg "Job in send_snapshot function $jobpid ended"
	done

}

# Fixed by AI (Claude): avconv instead of openRTSP, which writes PCM, MP3 and
# OPUS sound in a way that nothing can play. Browsers play AAC and MP3.
record_stream () {
	# -k: when the video stream stops in the middle, avconv ignores the first
	# signal and would wait for ever. The video server waits for this script, so
	# there would be no motion detection until the camera restarts.
	avconv="/system/sdcard/bin/busybox timeout -k 5 $((video_duration + 20)) /system/sdcard/bin/avconv"
	stream_url="rtsp://${USERNAME:+$USERNAME:$USERPASSWORD@}127.0.0.1:$PORT/unicast"
	raw="$video_tempfile-raw"
	# the sound is converted apart from the video: this avconv damages the first
	# picture when it has to wait for the sound
	$avconv -rtsp_transport tcp -analyzeduration 1000000 -i "$stream_url" -t "$video_duration" \
		-c copy -f matroska -y "$raw" < /dev/null 2> "$raw-log"
	if [ $? -ge 124 ]; then
		motion_log "the video stream stopped in the middle of a recording"
		# for the watchdog, which starts the video server again
		: > /run/rtsp_stalled
	fi
	# without the login, which is part of the address
	[ -s "$raw" ] || record_error=$(tr '\r' '\n' < "$raw-log" | grep . | tail -n 1 | sed 's#//[^/]*@#//#g')
	rm -f "$raw-log"
	case "$AUDIOFORMAT" in
		OFF) ;;
		MP3) $avconv -i "$raw" -c copy -f mp4 -y "$video_tempfile" < /dev/null ;;
		*)
			$avconv -i "$raw" -vn -c:a aac -strict experimental -b:a 32k -ar 16000 -ac 1 -f mp4 -y "$raw-sound" < /dev/null 2> "$raw-log"
			# only the header: there was no sound in the stream
			if [ "$(wc -c < "$raw-sound" 2>/dev/null || echo 0)" -lt 1500 ]; then
				no_sound=", without sound ($(tr '\r' '\n' < "$raw-log" | grep . | tail -n 1 | cut -c 1-120))"
				rm -f "$raw-sound"
				# for the watchdog, which looks whether the microphone still works
				: > /run/rtsp_silent
			fi
			rm -f "$raw-log"
			[ -s "$raw-sound" ] && $avconv -i "$raw" -i "$raw-sound" -map 0:v -map 1:a -c copy -f mp4 -y "$video_tempfile" < /dev/null
			;;
	esac
	[ -s "$video_tempfile" ] || $avconv -i "$raw" -c:v copy -an -f mp4 -y "$video_tempfile" < /dev/null
	rm -f "$raw" "$raw-sound"
	[ -s "$video_tempfile" ] && return

	# the way it was before, without sound
	debug_msg "avconv recorded nothing, trying openRTSP"
	/system/sdcard/bin/openRTSP -4 -w "$video_rtsp_w" -h "$video_rtsp_h" -f "$video_rtsp_f" -d "$video_duration" \
		-b "$((BITRATE * 100 + 150000))" "$stream_url" > "$video_tempfile"
}

record_video () {
	# We only want one video stream at a time. Try to grab an exclusive
	# flock on file descriptor 5. Bail out if another process already has
	# it. Touch the flock to update its mod time as a signal to the
	# background process to keep recording when motion is repeatedly
	# observed.
	touch /run/recording_video.flock
	exec 5<> /run/recording_video.flock
	if /system/sdcard/bin/busybox flock -n -x 5; then
		# Got the lock
		debug_msg "Begin recording to $video_tempfile for $video_duration seconds"

		if [ "$video_use_rtsp" = true ]; then
			# "timeout" leaves a process behind for a second, which must not
			# keep the lock: the next movement would have no video
			record_stream 5>&-
		else
			# Use avconv to stitch multiple JPEGs into 1fps video.
			# I couldn't get it working another way.
			# /dev/videoX inputs fail.
			# Localhost rtsp takes very long (10+ seconds) to start streaming and gets flaky when when memory or cpu are pegged.
			# This is a clungy method, but works well even at high res, fps, cpu, and memory load!
			( while [ "$(/system/sdcard/bin/busybox date "+%s")" -le "$(/system/sdcard/bin/busybox expr "$(/system/sdcard/bin/busybox stat -c "%X" /run/recording_video.flock)" + "$video_duration")" ]; do
					/system/sdcard/bin/getimage
					sleep 1
				done ) | /system/sdcard/bin/avconv -analyzeduration 0 -f image2pipe -r 1 -c:v mjpeg -c:a none -i - -c:v copy -c:a none -f mp4 -y "$video_tempfile"
		fi

		debug_msg "Finished recording"
	else
		record_error="busy with the video of the movement before"
	fi
}

if [ -f /tmp/last-night ]; then
        if [ -n "$night_mode_event_delay" ]; then
                if [ "$night_mode_event_delay" -gt 0 ]; then
                        now_ts="$(date +%s)"
                        night_ts="$(/system/sdcard/bin/busybox stat -c %Y /tmp/last-night)"
                        dt="$(($now_ts-$night_ts))"
                        if [ "$dt" -lt "$night_mode_event_delay" ]; then
                                ignored "the night mode changed $dt seconds ago"
                        fi
                fi
        fi
fi

# Turn on the amber led
if [ "$motion_trigger_led" = true ] ; then
	debug_msg "Trigger LED"
	yellow_led on
fi

# Prepare temp files
snapshot_tempfile=$(mktemp /tmp/snapshot-XXXXXXX)
video_tempfile=$(mktemp /tmp/video-XXXXXXX)

# Prepare filename, save datetime ASAP
group_pattern="${group_date_pattern:-+%Y-%m-%d}"
groupname=$(date "$group_pattern")
filename_pattern="${file_date_pattern:-+%Y-%m-%d_%H-%M-%S}"
filename=$(date "$filename_pattern")

# First, take a snapshot (always)
/system/sdcard/bin/getimage > "$snapshot_tempfile"
debug_msg "Got snapshot_tempfile=$snapshot_tempfile"

# Next send picture alerts in the background

send_snapshot &

# Fixed by AI (Claude): when the camera records all the time, the video is already
# being saved: it only gets this picture, which marks the movement in the list
if [ -n "$(/system/sdcard/bin/busybox find /run/recorder.block -mmin -3 2>/dev/null)" ]; then
	continuous=true
	save_video=false
	if [ ! -f /tmp/recorder.jpg ]; then
		/system/sdcard/bin/jpegoptim -m 40 --stdin --stdout --quiet < "$snapshot_tempfile" > "$snapshot_tempfile-r"
		if [ -s "$snapshot_tempfile-r" ]; then
			mv "$snapshot_tempfile-r" /tmp/recorder.jpg
			motion_log "movement: marked in the recording of all the time"
		else
			rm -f "$snapshot_tempfile-r"
		fi
	fi
fi

# Then, record video (if necessary)
if [ "$save_video" = true ] ||
   [ "$smb_video" = true ] ||
   [ "$publish_mqtt_video" = true ]
then
	record_video
	# Fixed by AI (Claude): an empty file is not a video
	if [ ! -s "$video_tempfile" ]; then
		motion_log "movement, but no video: ${record_error:-the video stream gave nothing}"
		save_video=false
		smb_video=false
		publish_mqtt_video=false
	fi
elif [ "$continuous" ]; then
	# without a video to wait for, the server would call this again at once
	sleep 5
else
	motion_log "movement (saving videos is off)"
fi

# Next, start background tasks for all configured video notifications

# Save the video
if [ "$save_video" = true ] ; then
	(
	debug_msg "Save video to $save_video_dir/$groupname/$filename.mp4"

	if [ ! -d "$save_video_dir/$groupname" ]; then
		mkdir -p "$save_video_dir/$groupname"
		chmod "$save_dirs_attr" "$save_video_dir/$groupname"
	fi

	# Limit the number of videos
	keep_days "$save_video_dir" "$max_video_days"

	chmod "$save_files_attr" "$video_tempfile"
	if cp "$video_tempfile" "$save_video_dir/$groupname/$filename.mp4"; then
		motion_log "movement: saved $groupname/$filename.mp4, $(($(wc -c < "$video_tempfile") / 1024)) KB$no_sound"
	else
		rm -f "$save_video_dir/$groupname/$filename.mp4"
		motion_log "movement, but the video could not be written to the card"
	fi
	# Fixed by AI (Claude): thumbnail for the list of events
	/system/sdcard/bin/jpegoptim -m 40 --stdin --stdout --quiet < "$snapshot_tempfile" > "$save_video_dir/$groupname/$filename.jpg"
	) &
fi

# FTP video stream
if [ "$ftp_video" = true ]; then
	(
	ftpput_cmd="/system/sdcard/bin/busybox ftpput"
	if [ "$ftp_username" != "" ]; then
		ftpput_cmd="$ftpput_cmd -u $ftp_username"
	fi
	if [ "$ftp_password" != "" ]; then
		ftpput_cmd="$ftpput_cmd -p $ftp_password"
	fi
	if [ "$ftp_port" != "" ]; then
		ftpput_cmd="$ftpput_cmd -P $ftp_port"
	fi
	ftpput_cmd="$ftpput_cmd $ftp_host"

	# We only want one video stream at a time. Try to grab an exclusive
	# flock on file descriptor 5. Bail out if another process already has
	# it. Touch the flock to update it's mod time as a signal to the
	# background process to keep recording when motion is repeatedly
	# observed.
	touch /run/ftp_motion_video_stream.flock
	exec 5<> /run/ftp_motion_video_stream.flock
	if /system/sdcard/bin/busybox flock -n -x 5; then
		# Got the lock
		debug_msg "Begin FTP video stream to ftp://$ftp_host/$ftp_videos_dir/$filename.avi for $video_duration seconds"

		# XXX Uses avconv to stitch multiple JPEGs into 1fps video.
		#  I couldn't get it working another way. /dev/videoX inputs
		#  fail. Localhost rtsp takes very long (10+ seconds) to start
		#  streaming and gets flaky when when memory or cpu are pegged.
		#  This is a clugy method, but works well even at high res,
		#  fps, cpu, and memory load!
		( while [ "$(/system/sdcard/bin/busybox date "+%s")" -le "$(/system/sdcard/bin/busybox expr "$(/system/sdcard/bin/busybox stat -c "%X" /run/ftp_motion_video_stream.flock)" + "$video_duration")" ]; do
				/system/sdcard/bin/getimage
				sleep 1
			done ) \
		| /system/sdcard/bin/avconv -analyzeduration 0 -f image2pipe -r 1 -c:v mjpeg -c:a none -i - -c:v copy -c:a none -f avi - 2>/dev/null \
		| $ftpput_cmd "$ftp_videos_dir/$filename.avi" - &
	else
		debug_msg "FTP video stream already running, continued another $video_duration seconds"
	fi

	# File descriptor 5 is inherited across fork to preserve lock,
	# so we can close it here.
	exec 5>&-
	) &
fi

# SMB snapshot and video
if [ "$smb_video" = true ]; then
	(
	smbclient_cmd="/system/bin/smbclient $smb_share"
	if [ "$smb_password" != "" ]; then
		smbclient_cmd="$smbclient_cmd $smb_password"
	else
		smbclient_cmd="$smbclient_cmd -N"
	fi
	if [ "$smb_username" != "" ]; then
		smbclient_cmd="$smbclient_cmd -U $smb_username"
	fi

	debug_msg "Saving SMB video to $smb_share/$smb_videos_path"
	video_tempfilename=${video_tempfile:5}
	$smbclient_cmd -D "$smb_videos_path" -c "lcd /tmp; mkdir $groupname; cd $groupname; put $video_tempfilename; rename $video_tempfilename $filename.mp4"
	) &
fi

# Publish a mqtt message
if [ "$publish_mqtt_video" = true ] ; then
	(
	. /system/sdcard/config/mqtt.conf

	debug_msg "Send MQTT video"
	/system/sdcard/bin/mosquitto_pub.bin -h "$HOST" -p "$PORT" -u "$USER" -P "$PASS" -t "$TOPIC"/motion/video $MOSQUITTOOPTS $MOSQUITTOPUBOPTS -f "$video_tempfile"

	) &
fi

# Run any user scripts.
for i in /system/sdcard/config/userscripts/motiondetection/*; do
	if [ -x "$i" ]; then
		debug_msg "Running: $i on $snapshot_tempfile"
		$i on "$snapshot_tempfile" "$video_tempfile" &
	fi
done

# Wait for all background jobs to finish before exiting and deleting tempfile
debug_msg "Waiting for background jobs to end:"
for jobpid in $(jobs -p); do
	wait "$jobpid"
	debug_msg " Job $jobpid ended"
done

debug_msg "Cleanup tempfiles"
rm "$snapshot_tempfile"
rm "$video_tempfile"

debug_msg "DONE"

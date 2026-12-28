#!/bin/sh
# GET snapshot.sh?res=high|low  ->  JPEG
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

read_request
printf 'Content-type: image/jpeg\r\nCache-Control: no-store\r\n\r\n'
if [ "$(param res)" = "low" ]; then
	getimage 2>/dev/null | jpegtran -scale 1/2
else
	getimage 2>/dev/null
fi

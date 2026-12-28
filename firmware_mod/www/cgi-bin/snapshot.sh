#!/bin/sh
# GET snapshot.sh  ->  JPEG. "res" is accepted and ignored: jpegtran -scale makes
# files that browsers and Home Assistant cannot open.
# Corrigido por IA (Claude).
. "${SD:-/system/sdcard}/scripts/web_lib.sh"

printf 'Content-type: image/jpeg\r\nCache-Control: no-store\r\n\r\n'
exec getimage 2>/dev/null

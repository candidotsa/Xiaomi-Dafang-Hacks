#!/bin/sh
# Fixed by AI (Claude): shared helpers for the web API (www/cgi-bin).
# Nothing that comes from a request is passed to eval or used unquoted.
# Sourced, never executed. Lives outside www so it cannot be requested.

SD="${SD:-/system/sdcard}"
CONF="$SD/config"
# lighttpd starts CGI programs with an almost empty environment
export PATH="$SD/bin:/bin:/sbin:/usr/bin:/usr/sbin:/system/bin"
export LD_LIBRARY_PATH="/thirdlib:/system/lib:$SD/lib"

# ---- responses ------------------------------------------------------------

json_escape() {
	printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g;s/"/\\"/g'
}

json_head() {
	printf 'Content-type: application/json\r\nCache-Control: no-store\r\n\r\n'
}

json_ok() {
	json_head
	printf '{"error":"false"}\n'
	exit 0
}

# json_fail <description> [http status]
json_fail() {
	# set_configs.sh silences the save functions and keeps the reply on fd 3
	[ -n "$REPLY_ON_FD3" ] && exec 1>&3
	printf 'Status: %s\r\n' "${2:-400 Bad Request}"
	json_head
	printf '{"error":"true","description":"%s","message":"%s"}\n' "$(json_escape "$1")" "$(json_escape "$1")"
	exit 0
}

# ---- request --------------------------------------------------------------

# Fills QUERY from the query string and, for POST, the form body.
read_request() {
	QUERY="$QUERY_STRING"
	if [ "$REQUEST_METHOD" = "POST" ]; then
		case "$CONTENT_LENGTH" in
			'' | *[!0-9]*) CONTENT_LENGTH=0 ;;
		esac
		[ "$CONTENT_LENGTH" -le 65536 ] || json_fail "Request too large" "413 Payload Too Large"
		POST_BODY=$(head -c "$CONTENT_LENGTH")
		QUERY="$POST_BODY${QUERY:+&$QUERY}"
	fi
}

url_decode() {
	local s="$1"
	s="${s//+/ }"
	# literal backslashes first, so that only %XX turns into an escape
	s="${s//\\/\\\\}"
	s="${s//%/\\x}"
	printf '%b' "$s"
}

# param <name>: prints the decoded value of the first occurrence.
# Returns 1 when the request does not have it.
param() {
	local pair oldifs="$IFS"
	set -f
	IFS='&'
	for pair in $QUERY; do
		case "$pair" in
			"$1="*)
				IFS="$oldifs"
				set +f
				url_decode "${pair#*=}"
				return 0
				;;
		esac
	done
	IFS="$oldifs"
	set +f
	return 1
}

# Cross site request forgery: browsers attach the saved password to requests
# started by any web page. Every browser identifies itself as Mozilla and only
# a page served by this camera can add the X-Requested-With header. Home
# Assistant and curl are not browsers.
require_same_origin() {
	case "$HTTP_USER_AGENT" in
		*Mozilla*)
			[ "$HTTP_X_REQUESTED_WITH" = "XMLHttpRequest" ] || json_fail "Cross-site request refused" "403 Forbidden"
			;;
	esac
}

require_post() {
	[ "$REQUEST_METHOD" = "POST" ] || json_fail "Use POST" "405 Method Not Allowed"
	require_same_origin
}

# ---- validation -----------------------------------------------------------

is_uint() {
	case "$1" in
		'' | *[!0-9]*) return 1 ;;
	esac
	[ "${#1}" -le 9 ]
}

# is_int_range <value> <min> <max>
is_int_range() {
	is_uint "${1#-}" || return 1
	[ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

is_decimal() {
	case "$1" in
		'' | . | *[!0-9.]* | *.*.*) return 1 ;;
	esac
	[ "${#1}" -le 9 ]
}

# is_one_of <value> <allowed>...
is_one_of() {
	local v="$1" a
	shift
	for a in "$@"; do
		[ "$v" = "$a" ] && return 0
	done
	return 1
}

# is_chars <value> <bracket expression body> [max length]
is_chars() {
	[ "${#1}" -le "${3:-128}" ] || return 1
	case "$1" in
		*[!$2]*) return 1 ;;
	esac
	return 0
}

# printable text without control characters
is_text() {
	[ "${#1}" -le "${2:-128}" ] || return 1
	[ "$(printf '%s' "$1" | tr -d '\000-\037\177')" = "$1" ]
}

# user name of the web page
web_user() {
	sed -n 's/^\([^#:][^:]*\):all:.*/\1/p' "$CONF/lighttpd.user" 2>/dev/null | head -n 1
}

# ---- configuration files ---------------------------------------------------

# conf_get <file> <key>
conf_get() {
	local v
	v=$(sed -n "s/^[[:space:]]*$2=//p" "$1" 2>/dev/null | tail -n 1)
	case "$v" in
		\'*\')
			v="${v#\'}"
			v="${v%\'}"
			v=$(printf '%s' "$v" | sed "s/'\\\\''/'/g")
			;;
		\"*\")
			v="${v#\"}"
			v="${v%\"}"
			;;
	esac
	printf '%s' "$v"
}

# conf_set <file> <key> <value>
# The configuration files are sourced by the shell, so anything that is not
# plainly safe is stored between single quotes. The key is never user input.
conf_set() {
	local file="$1" key="$2" value="$3" line
	case "$value" in
		*[!A-Za-z0-9_./:,+@%-]*) line="$key='$(printf '%s' "$value" | sed "s/'/'\\\\''/g")'" ;;
		*) line="$key=$value" ;;
	esac
	[ -f "$file" ] || : > "$file"
	KEY="$key" LINE="$line" awk '
		BEGIN { k = ENVIRON["KEY"] "="; l = ENVIRON["LINE"] }
		{ s = $0; sub(/^[ \t]+/, "", s) }
		index(s, k) == 1 { if (!done) print l; done = 1; next }
		{ print }
		END { if (!done) print l }
	' "$file" > "$file.tmp" && cat "$file.tmp" > "$file"
	rm -f "$file.tmp"
}

# conf_init <name>: create config/<name> from its .dist on first use
conf_init() {
	[ -f "$CONF/$1" ] || { [ -f "$CONF/$1.dist" ] && cp "$CONF/$1.dist" "$CONF/$1"; }
}

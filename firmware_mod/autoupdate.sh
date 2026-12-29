#!/bin/sh
# Fixed by AI (Claude): rewritten. Updates the card from GitHub.
#
#   autoupdate.sh check      writes the newest version to /tmp/update.latest
#   autoupdate.sh install    downloads what changed, then restarts the services
#   autoupdate.sh versions   writes the versions there are to /tmp/update.versions
#   autoupdate.sh install <version>   one of those, also an older one
#
# The connection is encrypted and checked, and every file is compared with the
# checksum that GitHub has for it. Nothing on the card changes before all the
# files have arrived. Your settings and passwords are never replaced.

SD="${SD:-/system/sdcard}"
LATEST=/tmp/update.latest
VERSIONS=/tmp/update.versions
# the update page of the ones before this could not always install another one
OLDEST=2.5.2
STATUS=/tmp/update.status
LOCK=/tmp/update.lock
NEW="$SD/.update"
CURL="$SD/bin/curl -sSfL --connect-timeout 10 --retry 2"
export PATH="$SD/bin:/bin:/sbin:/usr/bin:/usr/sbin"
# the camera's own system has no links for these two
stat() { "$SD/bin/busybox" stat "$@"; }
sha1sum() { "$SD/bin/busybox" sha1sum "$@"; }

# the running script is replaced by the update, so work from a copy
if [ "$1" = install ] && [ "$0" != /tmp/autoupdate.sh ]; then
	cp "$0" /tmp/autoupdate.sh && exec /bin/sh /tmp/autoupdate.sh "$@"
fi

say() {
	echo "$1"
	echo "$1" > "$STATUS"
}

fail() {
	say "Failed: $1"
	exit 1
}

[ -f "$SD/config/update.conf" ] || cp "$SD/config/update.conf.dist" "$SD/config/update.conf"
. "$SD/config/update.conf"
API="${UPDATE_API:-https://api.github.com/repos}"
RAW="${UPDATE_RAW:-https://raw.githubusercontent.com}"

# settings, passwords, keys, the list of services that start and your own scripts
is_kept() {
	case "$1" in
		config/update.conf.dist) return 1 ;;
		*.conf | *.user | etc/passwd | etc/shadow | root/*) return 0 ;;
		config/autostart/* | config/cron/* | config/userscripts/*) return 0 ;;
	esac
	return 1
}

# is_older 2.0.0-x 2.1.0-x: compares the three numbers
is_older() {
	printf '%s\n%s\n' "$1" "$2" | awk -F '[.-]' '{ v[NR] = $1 * 1000000 + $2 * 1000 + $3 } END { exit !(v[1] < v[2]) }'
}

find_latest() {
	COMMIT=$($CURL --max-time 20 -H 'Accept: application/vnd.github.sha' "$API/$UPDATE_REPO/commits/$UPDATE_BRANCH" 2>/tmp/update.err) ||
		fail "no answer from GitHub ($(head -n 1 /tmp/update.err | cut -c 1-120))"
	case "$COMMIT" in
		*[!0-9a-f]* | '') fail "unexpected answer from GitHub" ;;
	esac
	[ "${#COMMIT}" -eq 40 ] || fail "unexpected answer from GitHub"
	# the firmware from before the new web page has no version file: never go back to it
	VERSION=$($CURL --max-time 20 "$RAW/$UPDATE_REPO/$COMMIT/firmware_mod/www/version" 2>/dev/null) ||
		fail "$UPDATE_BRANCH has no version of this firmware"
	case "$VERSION" in
		*[!A-Za-z0-9._-]* | '') fail "unexpected version on GitHub" ;;
	esac
	CURRENT=$(cat "$SD/www/version" 2>/dev/null)
	# never offer an older version than the one on the card
	is_older "$VERSION" "$CURRENT" && VERSION=$CURRENT && OLDER=1
	echo "$VERSION" > "$LATEST"
}

# one line for each version, the newest first: <commit> <version> <title>
find_versions() {
	$CURL --max-time 40 -o /tmp/update.commits "$API/$UPDATE_REPO/commits?sha=$UPDATE_BRANCH&path=firmware_mod/www/version&per_page=50" 2>/tmp/update.err ||
		fail "no answer from GitHub ($(head -n 1 /tmp/update.err | cut -c 1-120))"
	# the first line of each commit is "2.5.10: what is new"
	jq -r '.[] | .sha + " " + (.commit.message | split("\n")[0])' /tmp/update.commits 2>/dev/null |
		sed -n 's/^\([0-9a-f]\{40\}\) \([0-9]\{1,3\}\.[0-9]\{1,3\}\.[0-9]\{1,3\}\): \(.*\)$/\1 \2-dafang \3/p' > "$VERSIONS.new"
	rm -f /tmp/update.commits
	: > "$VERSIONS"
	while read -r sha version title; do
		is_older "$version" "$OLDEST" || echo "$sha $version $title" >> "$VERSIONS"
	done < "$VERSIONS.new"
	rm -f "$VERSIONS.new"
	[ -s "$VERSIONS" ] || fail "no versions found on GitHub"
}

# the version that was chosen, from the list
find_chosen() {
	[ -s "$VERSIONS" ] || find_versions
	COMMIT=$(awk -v v="$1" '$2 == v { print $1; exit }' "$VERSIONS")
	[ "${#COMMIT}" -eq 40 ] || fail "$1 is not in the list of versions"
	VERSION=$($CURL --max-time 20 "$RAW/$UPDATE_REPO/$COMMIT/firmware_mod/www/version" 2>/dev/null)
	[ "$VERSION" = "$1" ] || fail "$1 was not found on GitHub"
}

# the checksum git uses: sha1 of "blob <size>", a zero byte and the contents
git_sha() {
	{ printf 'blob %s\000' "$(stat -c %s "$1")"; cat "$1"; } | sha1sum | cut -d ' ' -f 1
}

install() {
	mkdir "$LOCK" 2>/dev/null || { echo "An update is already running"; exit 1; }
	trap 'rm -rf "$LOCK" "$NEW" /tmp/update.tree /tmp/update.list' EXIT
	trap 'exit 1' INT TERM
	if [ "$1" ]; then
		say "Looking for $1"
		find_chosen "$1"
	else
		say "Looking for the newest version"
		find_latest
	fi
	if [ -n "$OLDER" ]; then
		say "Already up to date ($VERSION)"
		exit 0
	fi
	$CURL --max-time 60 -o /tmp/update.tree "$API/$UPDATE_REPO/git/trees/$COMMIT?recursive=1" || fail "could not read the list of files"
	[ "$(jq -r .truncated /tmp/update.tree)" = false ] || fail "the list of files is incomplete"
	jq -r '.tree[] | select(.type == "blob" and (.path | startswith("firmware_mod/"))) | "\(.sha) \(.size) \(.path[13:])"' /tmp/update.tree > /tmp/update.all || fail "could not read the list of files"
	[ "$(wc -l < /tmp/update.all)" -gt 100 ] || fail "the list of files is incomplete"

	say "Comparing the files on the card"
	: > /tmp/update.list
	TOTAL=0
	while read -r sha size path; do
		case "$path" in
			/* | ../* | */../* | *[!A-Za-z0-9_./+-]*) continue ;;
		esac
		if [ -f "$SD/$path" ]; then
			is_kept "$path" && continue
			[ "$(stat -c %s "$SD/$path")" = "$size" ] && [ "$(git_sha "$SD/$path")" = "$sha" ] && continue
		else
			case "$path" in
				config/autostart/* | root/* | */.gitkeep) continue ;;
			esac
		fi
		echo "$sha $path" >> /tmp/update.list
		TOTAL=$((TOTAL + size / 1024 + 1))
	done < /tmp/update.all
	rm -f /tmp/update.all
	COUNT=$(wc -l < /tmp/update.list)
	if [ "$COUNT" -eq 0 ]; then
		say "Already up to date ($VERSION)"
		exit 0
	fi
	FREE=$(df -k "$SD" | awk 'END { print $(NF - 2) }')
	[ "$FREE" -gt $((TOTAL + 10240)) ] || fail "not enough free space on the card"

	rm -rf "$NEW"
	N=0
	while read -r sha path; do
		N=$((N + 1))
		say "Downloading $N of $COUNT"
		mkdir -p "$NEW/$(dirname "$path")"
		$CURL --max-time 600 -o "$NEW/$path" "$RAW/$UPDATE_REPO/$COMMIT/firmware_mod/$path" < /dev/null || fail "could not download $path; nothing was changed"
		[ "$(git_sha "$NEW/$path")" = "$sha" ] || fail "$path arrived damaged; nothing was changed"
	done < /tmp/update.list
	sync

	say "Installing $VERSION"
	while read -r sha path; do
		mkdir -p "$SD/$(dirname "$path")"
		mv -f "$NEW/$path" "$SD/$path" || fail "could not write $path; run the update again"
		# FAT cards make every file executable, others do not
		chmod 755 "$SD/$path" 2>/dev/null
	done < /tmp/update.list
	sync
	say "Restarting the services"
	. "$SD/scripts/common_functions.sh"
	restart_services > /dev/null 2>&1
	sleep 5
	MORE=
	grep -qE ' (run\.sh|bin/busybox|lib/.*|driver.*|scripts/wifi\.sh)$' /tmp/update.list && : > /tmp/update.reboot
	# stays until the camera restarts, also when another update comes first
	[ -f /tmp/update.reboot ] && MORE=". Reboot when it suits you to finish"
	say "Installed $VERSION$MORE"
}

case "$1" in
	check) STATUS=/tmp/update.check; find_latest ;;
	versions) STATUS=/tmp/update.check; find_versions ;;
	install) install "$2" ;;
	*)
		echo "Usage: $0 check|versions|install [version]"
		exit 1
		;;
esac

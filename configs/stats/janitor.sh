#!/bin/sh
# Keeps the samples small, once a minute:
#
# - Stored samples (the bucket): a call folder that has not changed for STATS_MAX_AGE_DAYS,
#   counted in minutes, is removed whole. Whole, never file by file: the dashboard tells from a
#   call's oldest file whether it began before its room was created (room owners), and that
#   file must not go first. Room folders left empty go too. While the bucket is still over
#   STATS_CAP_MB megabytes, the call folders that changed longest ago go until it is under.
# - Staged samples (the media node's staging volume): files nobody has written to for an hour
#   are uploads that failed and wait for the next media node start. They are removed past
#   STATS_MAX_AGE_DAYS, and oldest first while staging is over STATS_STAGING_CAP_MB. A file the
#   media node still writes is never removed: that would free no space while it is open, and
#   lose the recording. So without parts (--samplesPartMinutes), long sessions can still grow
#   staging past the cap; see docs/stats.md.
#
# Folders whose name starts with a dot directly in the bucket are the gateway's own; they are
# left alone. Room and call names may start with a dot like any other.
BUCKET=/data/observertc
STAGING=/samples
CAP=${STATS_CAP_MB:-2048}
AGE=${STATS_MAX_AGE_DAYS:-30}
STAGING_CAP=${STATS_STAGING_CAP_MB:-4096}
# A staged file not written to for this long is not being recorded any more.
IDLE_MINUTES=60

# A whole number, 1 or more; anything else would remove too much (an age of 0) or nothing.
for setting in "STATS_MAX_AGE_DAYS=$AGE" "STATS_CAP_MB=$CAP" "STATS_STAGING_CAP_MB=$STAGING_CAP"; do
	case "${setting#*=}" in
		'' | *[!0-9]* | 0 | 0*)
			echo "janitor: ${setting%%=*} must be a whole number, 1 or more; not cleaning anything"
			exit 1
			;;
	esac
done
AGE_MINUTES=$((AGE * 24 * 60))

mkdir -p "$BUCKET"
echo "janitor: keeping $BUCKET under $CAP MB and $AGE days, $STAGING under $STAGING_CAP MB"

# The oldest of the paths on stdin, by modification time.
oldest() {
	xargs -r stat -c '%Y %n' 2>/dev/null | sort -n | head -n 1 | cut -d ' ' -f 2-
}

# Call folders, <host name>/<room>/<call>, outside the gateway's own folders.
calls() {
	find "$BUCKET" -mindepth 3 -maxdepth 3 -type d ! -path "$BUCKET/.*" "$@"
}

# Staged files the media node is not writing to.
idle_staged() {
	[ -d "$STAGING" ] || return 0
	find "$STAGING" -maxdepth 1 -type f -mmin +"$IDLE_MINUTES" "$@"
}

while :; do
	calls -mmin +"$AGE_MINUTES" | while IFS= read -r old; do
		echo "janitor: unchanged for $AGE days, removing $old"
		rm -rf "$old"
	done
	# Room folders left empty, names with a leading dot too.
	find "$BUCKET" -mindepth 2 -maxdepth 2 -type d -empty ! -path "$BUCKET/.*" -exec rmdir {} \; 2>/dev/null

	used=$(du -sm "$BUCKET" 2>/dev/null | cut -f1)
	while [ "${used:-0}" -gt "$CAP" ]; do
		call=$(calls | oldest)
		[ -n "$call" ] || break
		echo "janitor: $used MB stored, removing $call"
		rm -rf "$call"
		used=$(du -sm "$BUCKET" 2>/dev/null | cut -f1)
	done

	idle_staged -mmin +"$AGE_MINUTES" | while IFS= read -r old; do
		echo "janitor: staged and not uploaded for $AGE days, removing $old"
		rm -f "$old"
	done
	staged=$(du -sm "$STAGING" 2>/dev/null | cut -f1)
	while [ "${staged:-0}" -gt "$STAGING_CAP" ]; do
		file=$(idle_staged | oldest)
		if [ -z "$file" ]; then
			# Said once per minute at most, while it lasts.
			echo "janitor: $staged MB staged, over $STAGING_CAP MB, and all of it still being recorded; turn on parts (docs/stats.md)"
			break
		fi
		echo "janitor: $staged MB staged, removing $file, which failed to upload"
		rm -f "$file"
		staged=$(du -sm "$STAGING" 2>/dev/null | cut -f1)
	done

	sleep 60
done

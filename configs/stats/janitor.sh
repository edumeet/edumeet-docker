#!/bin/sh
# Keeps the samples bucket small: call folders that have not changed for STATS_MAX_AGE_DAYS days
# are removed, and when the bucket is still over STATS_CAP_MB megabytes, the call folders that
# changed longest ago go until it is under again. Runs once a minute.
BUCKET=/data/observertc
CAP=${STATS_CAP_MB:-2048}
AGE=${STATS_MAX_AGE_DAYS:-30}
mkdir -p "$BUCKET"
echo "janitor: keeping $BUCKET under $CAP MB and $AGE days"
while :; do
	# <host name>/<room>/<call>
	find "$BUCKET" -mindepth 3 -maxdepth 3 -type d -mtime +"$AGE" 2>/dev/null | while IFS= read -r old; do
		case "$old" in "$BUCKET"/.*) continue ;; esac
		echo "janitor: older than $AGE days, removing $old"
		rm -rf "$old"
	done
	# Room folders left empty.
	for room in "$BUCKET"/*/*/; do
		[ -d "$room" ] && rmdir "$room" 2>/dev/null
	done
	used=$(du -sm "$BUCKET" 2>/dev/null | cut -f1)
	while [ "${used:-0}" -gt "$CAP" ]; do
		oldest=$(ls -dt "$BUCKET"/*/*/*/ 2>/dev/null | tail -n 1)
		[ -n "$oldest" ] || break
		echo "janitor: $used MB used, removing $oldest"
		rm -rf "$oldest"
		used=$(du -sm "$BUCKET" 2>/dev/null | cut -f1)
	done
	sleep 60
done

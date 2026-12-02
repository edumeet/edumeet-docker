#!/bin/bash
#
# stats-setup.sh
#
# Writes the keys of the call quality dashboard (docker-compose.stats.yml) into stats/:
#   stats/s3-write.env    key of the gateway the media node writes through
#   stats/media-node.env  the same key, as the media node reads it
#   stats/s3-read.env     key of the read-only gateway
#   stats/dashboard.env   the read-only key, the session secret, and the sign-in settings
#
# A file that exists is left alone, so running it again changes nothing. A key whose one file
# was removed is written again from the other. To make new keys, remove both files of a pair. Run from the installation directory. See docs/stats.md.

set -euo pipefail

RED='\033[1;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NOCOLOR='\033[0m'

if [ ! -f docker-compose.stats.yml ]; then
	echo -e "${RED}Run this from the installation directory (where docker-compose.stats.yml is).${NOCOLOR}"
	exit 1
fi

# Not `tr </dev/urandom | head`: head closing the pipe kills tr, and pipefail stops the script.
random() {
	local s
	s=$(head -c 4096 /dev/urandom | LC_ALL=C tr -dc A-Za-z0-9)
	printf '%s' "${s:0:$1}"
}

umask 077
mkdir -p stats
chmod 700 stats

write() {
	local file=$1
	shift
	if [ -e "$file" ]; then
		echo -e "${YELLOW}$file exists, left as it is${NOCOLOR}"
		return
	fi
	printf '%s\n' "$@" > "$file"
	chmod 600 "$file"
	echo -e "${GREEN}$file written${NOCOLOR}"
}

# Each key goes into two files: the gateway's, and that of who uses it. Take it from whichever
# of the two exists, so that removing one file does not leave the pair with different keys.
# A new key only when neither exists.
key_of() {
	local file=$1 id_var=$2 secret_var=$3
	[ -f "$file" ] || return 0
	printf '%s %s\n' "$(sed -n "s/^$id_var=//p" "$file")" "$(sed -n "s/^$secret_var=//p" "$file")"
}

pair_key() {
	local name=$1 prefix=$2 gateway=$3 user=$4 user_id_var=$5 user_secret_var=$6
	local from_gateway from_user
	from_gateway=$(key_of "$gateway" ROOT_ACCESS_KEY_ID ROOT_SECRET_ACCESS_KEY)
	from_user=$(key_of "$user" "$user_id_var" "$user_secret_var")
	if [ -n "$from_gateway" ] && [ -n "$from_user" ] && [ "$from_gateway" != "$from_user" ]; then
		echo -e "${RED}$gateway and $user hold different $name keys. Remove both to make a new one.${NOCOLOR}" >&2
		exit 1
	fi
	local key=${from_gateway:-$from_user}
	if [ -z "$key" ]; then
		key="$prefix$(random 18) $(random 40)"
	fi
	# Never a key with a part missing: a gateway takes an empty one.
	case "$key" in
		' '* | *' ')
			echo -e "${RED}The $name key in $gateway or $user is incomplete. Remove both to make a new one.${NOCOLOR}" >&2
			exit 1
			;;
	esac
	printf '%s' "$key"
}

WRITE_KEY=$(pair_key write mn stats/s3-write.env stats/media-node.env STATS_S3_ACCESS_KEY_ID STATS_S3_SECRET_ACCESS_KEY)
WRITE_ID=${WRITE_KEY% *}
WRITE_SECRET=${WRITE_KEY#* }
READ_KEY=$(pair_key read ro stats/s3-read.env stats/dashboard.env S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY)
READ_ID=${READ_KEY% *}
READ_SECRET=${READ_KEY#* }

write stats/s3-write.env \
	"ROOT_ACCESS_KEY_ID=$WRITE_ID" \
	"ROOT_SECRET_ACCESS_KEY=$WRITE_SECRET"
write stats/media-node.env \
	"STATS_S3_ACCESS_KEY_ID=$WRITE_ID" \
	"STATS_S3_SECRET_ACCESS_KEY=$WRITE_SECRET"
write stats/s3-read.env \
	"ROOT_ACCESS_KEY_ID=$READ_ID" \
	"ROOT_SECRET_ACCESS_KEY=$READ_SECRET"
MAIN_DOMAIN=$(sed -n 's/^MAIN_DOMAIN=//p' .env 2>/dev/null | tr -d '"' | head -n 1)
MAIN_DOMAIN=${MAIN_DOMAIN:-<main-domain>}

write stats/dashboard.env \
	"S3_ACCESS_KEY_ID=$READ_ID" \
	"S3_SECRET_ACCESS_KEY=$READ_SECRET" \
	"AUTH_SECRET=$(random 48)" \
	"" \
	"# Sign-in, see docs/stats.md. One of the two below, never both." \
	"" \
	"# eduMEET accounts: super admins see every host name, tenant admins and owners the" \
	"# host names of their own tenant, at https://<host name>/stats." \
	"AUTH_MODE=management" \
	"MGMT_URL=http://edumeet-management-server:3030" \
	"" \
	"# Or Keycloak: everybody with the role sees the calls of the main domain. Put a # in" \
	"# front of the two lines above and remove it from these." \
	"#AUTH_PUBLIC_URL=https://$MAIN_DOMAIN/stats" \
	"#S3_PREFIX=$MAIN_DOMAIN/" \
	"#OIDC_ISSUER=https://$MAIN_DOMAIN/kc/realms/<realm>" \
	"#OIDC_CLIENT_ID=edumeet-stats" \
	"#OIDC_CLIENT_SECRET=" \
	"#OIDC_ALLOW_CLAIM=roles" \
	"#OIDC_ALLOW_VALUES=stats-viewer"

echo
echo -e "${YELLOW}Next:${NOCOLOR} follow docs/stats.md for the lines in .env and the client and room"
echo "      server settings. stats/dashboard.env signs in with eduMEET accounts; for Keycloak instead,"
echo "      see the comments in it."

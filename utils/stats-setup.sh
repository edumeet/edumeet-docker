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
# A file that exists is left alone, so running it again changes nothing. To make new keys,
# remove the files first. Run from the installation directory. See docs/stats.md.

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

# The write key goes into two files; take it from the gateway's file if that one exists already.
if [ -f stats/s3-write.env ]; then
	WRITE_ID=$(sed -n 's/^ROOT_ACCESS_KEY_ID=//p' stats/s3-write.env)
	WRITE_SECRET=$(sed -n 's/^ROOT_SECRET_ACCESS_KEY=//p' stats/s3-write.env)
else
	WRITE_ID="mn$(random 18)"
	WRITE_SECRET=$(random 40)
fi
if [ -f stats/s3-read.env ]; then
	READ_ID=$(sed -n 's/^ROOT_ACCESS_KEY_ID=//p' stats/s3-read.env)
	READ_SECRET=$(sed -n 's/^ROOT_SECRET_ACCESS_KEY=//p' stats/s3-read.env)
else
	READ_ID="ro$(random 18)"
	READ_SECRET=$(random 40)
fi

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

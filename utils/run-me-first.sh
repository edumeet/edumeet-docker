#!/bin/bash

RED='\033[1;31m'
GREEN='\033[0;32m'
NOCOLOR='\033[0m'

# Check curl is installed
if ! [ -x "$(command -v curl)" ]; then
  echo -e "${RED}Error: curl is not installed." >&2
  exit 1
fi

# Check docker is installed
if ! [ -x "$(command -v docker)" ]; then
  echo -e "${RED}Error: docker is not installed." >&2
  exit 1
fi

# Check jq is installed
if ! [ -x "$(command -v jq)" ]; then
    echo -e "${RED}Error: jq is not installed." >&2
    exit 1
fi

if ! [ -f .env ] || ! [ -f docker-compose.yml ]; then
    echo -e "${RED}Error: run this script from the installation directory, as ./utils/run-me-first.sh${NOCOLOR}" >&2
    exit 1
fi

source .env

# .env holds the secrets this script writes into it: only its owner may read it.
chmod 600 .env

# Keys and passwords are in more files than .env: configs/mgmt/default.json has the key that
# signs every login, certs/ and certbot/ have the TLS keys. No other account of this host may
# enter the installation. The containers are not affected: each gets its files mounted.
chmod go-rwx .

# Earlier versions of this script wrote the admin password into this file. It reads the password
# from the environment now; put the file back as it is in the repository.
PWCHANGE=configs/_mgmt_pwchange/202310300000000_migrate.ts
if ! grep -q 'process.env.MANAGEMENT_PASSWORD' "$PWCHANGE"; then
    if git checkout -- "$PWCHANGE" 2>/dev/null && grep -q 'process.env.MANAGEMENT_PASSWORD' "$PWCHANGE"; then
        echo -e "${GREEN}${PWCHANGE} no longer contains the admin password${NOCOLOR}"
    else
        echo -e "${RED}${PWCHANGE} still contains the admin password. Replace it with the file from the repository.${NOCOLOR}"
    fi
fi

# Older versions of .env switched TLS certificate verification off for the Node services.
sed -i '/^NODE_TLS_REJECT_UNAUTHORIZED=/d; /^# for internal http communication between components$/d' .env

echo -e "
${GREEN}Step 1.${NOCOLOR}
Updating configuration example files can be done from https://github.com/edumeet components repository.
CHANGELOG is UPDATED at CHANGELOG.md"

curl -s "https://raw.githubusercontent.com/edumeet/edumeet/refs/heads/main/CHANGELOG.md" -o "CHANGELOG.md"

mkdir -p examples/app
curl -s "https://raw.githubusercontent.com/${REPOSITORY}/${EDUMEET_CLIENT}/${BRANCH_CLIENT}/public/config/config.example.js" -o "examples/app/config.example.js"

mkdir -p examples/server
curl -s "https://raw.githubusercontent.com/${REPOSITORY}/${EDUMEET_SERVER}/${BRANCH_SERVER}/config/config.example.json" -o "examples/server/config.example.json"


for confDir in {app,nginx,server,mgmt,mgmt-client}
do
  for exConfFile in $(echo ./configs/${confDir}/*example*)
    do
      confFile=${exConfFile/.example/}
      if [ -f ${confFile} ]
      then
        echo -e "Config ${confFile} exist, ${RED}skipping...${NOCOLOR}"
        rm ${exConfFile}  &>/dev/null
      elif [ -f ${exConfFile} ]
      then
        echo -e "Creating ${confFile} from ${exConfFile}. ${RED}Please check configuration parameters!${NOCOLOR}"
        mv ${exConfFile} ${confFile} &>/dev/null
      fi
  done
done

# Update TAG version
# VERSION=$(curl -s "https://raw.githubusercontent.com/edumeet/${EDUMEET_SERVER}/${BRANCH_SERVER}/package.json" | grep version | sed -e 's/^.*:\ \"\(.*\)\",/\1/')
while [ -z "$MAIN_DOMAIN" ] || [ $MAIN_DOMAIN == "edumeet.example.com" ]; do
    read -e -p "
UPDATE DOMAIN NAME (edumeet.example.com): " MAIN_DOMAIN
done

sed -i "s/^.*MAIN_DOMAIN=.*$/MAIN_DOMAIN=${MAIN_DOMAIN}/" .env

while [ -z "$MEDIA_DOMAIN" ] || [ $MEDIA_DOMAIN == "edumeet.example.com" ]; do
    read -e -p "
UPDATE MEDIA_DOMAIN (media.edumeet.example.com): " MEDIA_DOMAIN
done

sed -i "s/^.*MEDIA_DOMAIN=.*$/MEDIA_DOMAIN=${MEDIA_DOMAIN}/" .env




while [ -z "$MANAGEMENT_USERNAME" ] || [ $MANAGEMENT_USERNAME == "edumeet-admin@localhost" ]; do
    read -e -p "
UPDATE management-server admin user in mail format (edumeet-admin@localhost): " MANAGEMENT_USERNAME
    if [ "$MANAGEMENT_USERNAME" == "edumeet-admin@localhost" ]
    then
        echo "edumeet-admin@localhost is the default user and not allowed; choose another one."
    fi
done

while [ -z $MANAGEMENT_PASSWORD ] || [ $MANAGEMENT_PASSWORD == "supersecret" ]; do
    RECOMMENDED_PW=`tr -dc A-Za-z0-9 </dev/urandom | head -c 13 ; echo ''`
    read -e -p "
UPDATE management-server admin password (supersecret ->recommended: ${RECOMMENDED_PW}): " MANAGEMENT_PASSWORD
    if [ -z $MANAGEMENT_PASSWORD ]
    then
        MANAGEMENT_PASSWORD=$RECOMMENDED_PW
    elif [ "$MANAGEMENT_PASSWORD" == "supersecret" ]
    then
        echo "supersecret is the default password and not allowed; choose another one."
    fi
done

# The management server sets these for the first user when it creates the database, see
# configs/_mgmt_pwchange/202310300000000_migrate.ts.
sed -i "s/^.*MANAGEMENT_USERNAME=.*$/MANAGEMENT_USERNAME=${MANAGEMENT_USERNAME}/" .env
sed -i "s/^.*MANAGEMENT_PASSWORD=.*$/MANAGEMENT_PASSWORD=${MANAGEMENT_PASSWORD}/" .env


while [ -z "$KEYCLOAK_ADMIN" ] || [ $KEYCLOAK_ADMIN == "edumeet" ]; do
    read -e -p "
UPDATE KEYCLOAK_ADMIN user: " KEYCLOAK_ADMIN
    if [ "$KEYCLOAK_ADMIN" == "edumeet" ]
    then
        echo "edumeet is the default user and not allowed; choose another one."
    fi
done

while [ -z $KEYCLOAK_ADMIN_PASSWORD ] || [ $KEYCLOAK_ADMIN_PASSWORD == "edumeet" ]; do
    RECOMMENDED_PW=`tr -dc A-Za-z0-9 </dev/urandom | head -c 13 ; echo ''`
    read -e -p "
UPDATE KEYCLOAK_ADMIN_PASSWORD (edumeet ->recommended: ${RECOMMENDED_PW}): " KEYCLOAK_ADMIN_PASSWORD
    if [ -z $KEYCLOAK_ADMIN_PASSWORD ]
    then
        KEYCLOAK_ADMIN_PASSWORD=$RECOMMENDED_PW
    elif [ "$KEYCLOAK_ADMIN_PASSWORD" == "edumeet" ]
    then
        echo "edumeet is the default password and not allowed; choose another one."
    fi
done

sed -i "s/^.*KEYCLOAK_ADMIN=.*$/KEYCLOAK_ADMIN=${KEYCLOAK_ADMIN}/" .env
sed -i "s/^.*KEYCLOAK_ADMIN_PASSWORD=.*$/KEYCLOAK_ADMIN_PASSWORD=${KEYCLOAK_ADMIN_PASSWORD}/" .env

regex="^(([-a-zA-Z0-9\!#\$%\&\'*+/=?^_\`{\|}~]+|(\"([][,:;<>\&@a-zA-Z0-9\!#\$%\&\'*+/=?^_\`{\|}~-]|(\\\\[\\ \"]))+\"))\.)*([-a-zA-Z0-9\!#\$%\&\'*+/=?^_\`{\|}~]+|(\"([][,:;<>\&@a-zA-Z0-9\!#\$%\&\'*+/=?^_\`{\|}~-]|(\\\\[\\ \"]))+\"))@\w((-|\w)*\w)*\.(\w((-|\w)*\w)*\.)*\w{2,4}$"


echo -e "

${GREEN}Step 2.${NOCOLOR}
Updating TAG version in .env file extracted from edumeet version"

#VERSION=4.x-$(date '+%Y%m%d')-nightly
VERSION=$(curl -L --fail -s "https://hub.docker.com/v2/repositories/${REPOSITORY}/${EDUMEET_CLIENT}/tags/?page_size=1000&name=stable" |	jq '.results | .[] | .name' -r | 	sed 's/latest//' | 	sort --version-sort | tail -n 1 | grep 4)
sed -i "s/^.*TAG.*$/TAG=${VERSION}/" .env
if [ -z "$LISTEN_IP" ]
then
    LISTEN_IP=$(hostname -I | awk '{print $1}')
    echo -e "${GREEN}setting LISTEN_IP to {$LISTEN_IP} ${NOCOLOR}"
    sed -i "s/^.*LISTEN_IP.*$/LISTEN_IP=${LISTEN_IP}/" .env
        
fi
if [ -z "$EXTERNAL_IP" ]
then
    EXTERNAL_IP=$(hostname -I | awk '{print $1}')
    echo -e "${GREEN}setting EXTERNAL_IP to {$EXTERNAL_IP} ${NOCOLOR}"
    sed -i "s/^.*EXTERNAL_IP.*$/EXTERNAL_IP=${EXTERNAL_IP}/" .env
fi
if [ -z "$LOCAL_IP" ] || [ "$LOCAL_IP" = "0.0.0.0" ]
then
    LOCAL_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1)}')
    [ -z "$LOCAL_IP" ] && LOCAL_IP=$(hostname -I | awk '{print $1}')
    echo -e "${GREEN}setting LOCAL_IP to {$LOCAL_IP} ${NOCOLOR}"
    if grep -q "^LOCAL_IP=" .env
    then
        sed -i "s/^LOCAL_IP=.*$/LOCAL_IP=${LOCAL_IP}/" .env
    else
        echo "LOCAL_IP=${LOCAL_IP}" >> .env
    fi
fi

# The media node's own TLS key and certificate, which the room-server pins
./utils/media-node-cert.sh || exit 1



echo -e "Current tag: ${RED}${VERSION}${NOCOLOR}
IP found : ${RED}${LISTEN_IP}${NOCOLOR}
External IP found : ${RED}${EXTERNAL_IP}${NOCOLOR}
${GREEN}Step 3.${NOCOLOR}
To get latest images run the following or build it with running \"docker-compose up\":

${RED}
docker pull edumeet/${EDUMEET_MN_SERVER}:${VERSION}
docker pull edumeet/${EDUMEET_CLIENT}:${VERSION}
docker pull edumeet/${EDUMEET_SERVER}:${VERSION}
docker pull edumeet/${EDUMEET_MGMT_SERVER}:${VERSION}

"
ACK=$(ack edumeet.example.com --ignore-file=is:README.md --ignore-file=is:run-me-first.sh --ignore-file=is:gen_cert.sh)
ACK_LOCALHOST=$(ack localhost --ignore-file=is:README.md --ignore-file=is:run-me-first.sh --ignore-file=is:.env  --ignore-file=is:mgmt.sh --ignore-file=is:gen_cert.sh)

echo -e "
${GREEN}Step 4.${NOCOLOR}

Change configs to your desired configuration.
By default (single domain setup):
- configs/server/config.json
  'tls' options shoud be removed when running behind proxy
  'host' shoud be 'http://mgmt:3030',
  'hostname' shoud be your IP:   '${LISTEN_IP}',
- configs/app/config.js
   managementUrl shoud be domain name 'https://${MAIN_DOMAIN}/mgmt'


Change domain in the following files:
${ACK}
${ACK_LOCALHOST}
${GREEN}Step 5.${NOCOLOR}
DONE!
*Dont forget to update cert files.
${RED}Please see README file for further configuration instructions.${NOCOLOR}
"



# APP/ CLIENT
if grep -Fq 'localhost' configs/app/config.js
then
    read -e -p "
Do you want to set managementUrl to https://${MAIN_DOMAIN}/mgmt from .env file in app/config.js (recommended)? [Y/n] " YN

    if  [[ $YN == "y" || $YN == "Y" || $YN == "" ]] 
    then 
        sed -i "/"managementUrl"/c managementUrl: \"https://${MAIN_DOMAIN}/mgmt\","  configs/app/config.js
        echo "done"
    fi
else
    echo "room-client OK"
fi
if grep -Fq 'edumeet.example.com' configs/app/config.js
then
    read -e -p "
Do you want to set managementUrl to https://${MAIN_DOMAIN}/mgmt from .env file in app/config.js (recommended)? [Y/n] " YN

    if  [[ $YN == "y" || $YN == "Y" || $YN == "" ]] 
    then 
        sed -i "/"managementUrl"/c managementUrl: \"https://${MAIN_DOMAIN}/mgmt\","  configs/app/config.js
        echo "done"
    fi
else
    echo "room-client OK"
fi


# MGMT-SERVER
if grep -Fq 'edumeet.example.com' configs/mgmt/default.json 
then
    read -e -p "
Do you want to replace edumeet.example.com domain in management-server config files to ${MAIN_DOMAIN} in mgmt/default.json (recommended)?[Y/n] " YN
    if  [[ $YN == "y" || $YN == "Y" || $YN == "" ]]
    then 
        sed -i -e "s/edumeet.example.com/${MAIN_DOMAIN}/g" configs/mgmt/default.json 
        
        echo "done"
    fi
fi
# KEYCLOAK( auth )
if grep -Fq 'edumeet.example.com' configs/kc/dev.json
then
    read -e -p "
Do you want to update Keycloak dev realm to your domain : ${MAIN_DOMAIN} from .env file in kc/dev.json (recommended)? [Y/n] " YN

    if  [[ $YN == "y" || $YN == "Y" || $YN == "" ]] 
    then 
        sed -i "/"adminUrl"/c \"adminUrl\": \"https://${MAIN_DOMAIN}/mgmt/*\","  configs/kc/dev.json
        sed -i "/"edumeet.example.com"/c \"rootUrl\": \"https://${MAIN_DOMAIN}/\","  configs/kc/dev.json

        echo "done"
    fi
else
    echo "keycloak dev realm OK"
fi


if [ -z "$MEDIA_SECRET" ]
then
    echo "generating new secret for media service communication"
    RECOMMENDED_SECRET=`tr -dc A-Za-z0-9 </dev/urandom | head -c 40 ; echo ''`
    sed -i "s/^.*MEDIA_SECRET=.*$/MEDIA_SECRET=${RECOMMENDED_SECRET}/" .env
    echo "MEDIA_SECRET=${RECOMMENDED_SECRET}"
fi

./utils/create-cert.sh
chmod 600 rsa_4096_priv.pem

echo 'generating new secret for management service communication [PUB]'
MGMT_PUB=`./utils/convert.sh rsa_4096_pub.pem`
MGMT_PUB_ESCAPED=$(echo "$MGMT_PUB" | sed 's%\\n%\\\\\\\\n%g')

sed -i "s%^.*MGMT_PUB=.*$%MGMT_PUB=\"${MGMT_PUB_ESCAPED}\"%" .env
echo "MGMT_PUB=\"${MGMT_PUB}\""
echo 'generating new secret for management service communication [PRIV]'
MGMT_PRIV=`./utils/convert.sh rsa_4096_priv.pem`
MGMT_PRIV_ESCAPED=$(echo "$MGMT_PRIV" | sed 's%\\n%\\\\n%g')

sed -i "s%^.*MGMT_PRIV=.*$%MGMT_PRIV=\"${MGMT_PRIV_ESCAPED}\"%" .env
echo 'MGMT_PRIV is written to .env (a private key: not shown here)'

sed -i -e "s%secret\":.*%secret\": \"${MGMT_PRIV_ESCAPED}\",%" configs/mgmt/default.json

# Generate invite worker secrets (AES-256-GCM key + HMAC secret for RSVP tokens)
if grep -Fq 'REPLACE_ME_invite_encryption_key' configs/mgmt/default.json
then
    echo 'generating new secret for invite credential encryption'
    INVITES_ENC=`tr -dc A-Fa-f0-9 </dev/urandom | head -c 64`
    sed -i "s%\"encryptionKey\": \"REPLACE_ME_invite_encryption_key\"%\"encryptionKey\": \"${INVITES_ENC}\"%" configs/mgmt/default.json
fi
if grep -Fq 'REPLACE_ME_invite_rsvp_token_secret' configs/mgmt/default.json
then
    echo 'generating new secret for invite RSVP tokens'
    INVITES_HMAC=`tr -dc A-Za-z0-9 </dev/urandom | head -c 64`
    sed -i "s%\"rsvpTokenSecret\": \"REPLACE_ME_invite_rsvp_token_secret\"%\"rsvpTokenSecret\": \"${INVITES_HMAC}\"%" configs/mgmt/default.json
fi

echo "If you want to generate cert(s) with Let's Encrypt run ./utils/gen_cert.sh"
echo "You can start the application with ./utils/gen_cert.sh or docker compose up"





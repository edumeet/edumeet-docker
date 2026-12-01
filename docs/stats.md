# Call quality dashboard

The [call quality dashboard](https://github.com/edumeet/edumeet-stats-dashboard)
shows what happened in a call: each participant's connection, audio and video
quality, ICE candidates and TURN use, and the media node's view of the call. It
is for administrators and support, to answer "why was the call bad?" after the
fact.

It is optional and off by default. When it is on:

1. Clients send WebRTC statistics to their media node every few seconds.
2. The media node writes one file per participant and uploads it to a storage
   gateway when the participant leaves. When the call ends, the media node also
   uploads a call summary.
3. The dashboard at `https://<host name>/stats` reads them from a second,
   read-only gateway. It requires a sign-in.

Everything runs on this host. `docker-compose.stats.yml` adds the services:

| Service | Purpose |
| --- | --- |
| `stats-s3` | S3 gateway ([Versity](https://github.com/versity/versitygw)) the media node writes through, on `127.0.0.1:7070` only |
| `stats-s3-ro` | Read-only gateway for the dashboard, on an internal network; the volume is mounted read-only |
| `stats-janitor` | Removes samples older than `STATS_MAX_AGE_DAYS` (30), keeps them under `STATS_CAP_MB` (2048), and removes staged files that failed to upload above `STATS_STAGING_CAP_MB` (4096) |
| `edumeet-stats` | The dashboard, behind the proxy at `/stats` |
| `stats-init` | Runs once at start: gives the staging volume to the media node's user and creates the bucket. It ends normally even when that fails, so the media node always starts; when samples are missing, `docker compose logs stats-init` says whether it failed |

## What is stored

Read this before you turn it on, and tell your users: link a privacy notice
from the client (`privacyUrl` in `configs/app/config.js`).

The samples contain:
- the participants' display names, or masked names (see below),
- the room name,
- the participants' IP addresses, including local network addresses,
- browser and operating system, and device names (camera, microphone),
- connection and media statistics.

Display names are masked when `obfuscateDisplayName` is on in the client
configuration: `Jane Doe` is stored as `J••• D••`. Room names can be replaced by
the room's random session id (`obfuscateRoomName` below).

Samples are kept for `STATS_MAX_AGE_DAYS` days (30) after the call: a call is
removed whole once nothing in it has changed for that long, checked once a
minute. When the samples take more than
`STATS_CAP_MB` megabytes (2048), the calls that changed longest ago are removed
first. Change either in `.env`.

## Turn it on

1. Create the keys. Run this in the installation directory:

   ```bash
   ./utils/stats-setup.sh
   ```

   It writes four files to `stats/` (mode 600), each with only the keys its
   service needs. If a file exists already, the script leaves it alone.

2. Choose the sign-in in `stats/dashboard.env`. The setup script writes the
   first one; set up only one of the two. Until a sign-in is configured, the
   dashboard answers every request with 503.

   **eduMEET accounts** (`AUTH_MODE=management`, the default). Who may see
   what is set in the management UI; nothing needs setting up in Keycloak.
   - Super administrators see the calls of any host name.
   - Tenant administrators and tenant owners see the calls of their own
     tenant's host names.
   - Room owners see the calls of their own rooms since each room was
     created, with display names, but with network addresses masked
     (`192.168.x.x`) and without device names
     ([edumeet-stats-dashboard#16](https://github.com/edumeet/edumeet-stats-dashboard/pull/16)).
     They see a call only once it has ended, and only when the media node
     uploads samples in parts (`--samplesPartMinutes`, step 3): a part's name
     carries its start by the media node's clock, which is how the dashboard
     knows the call began after the room was created.
   - Nobody else gets in.

   Each person opens the dashboard on the host name whose calls they want to
   see, `https://<host name>/stats`, after signing in to eduMEET on that site.
   This needs a dashboard image with
   [edumeet-stats-dashboard#12](https://github.com/edumeet/edumeet-stats-dashboard/pull/12),
   and for room owners #13 and #16 as well. Until those are merged, an image
   built from `main` (step 3) knows only the Keycloak sign-in and answers 503
   with `AUTH_MODE=management`.

   ```bash
   AUTH_MODE=management
   MGMT_URL=http://edumeet-management-server:3030
   ```

   **Keycloak.** One role, and only the main domain's calls. For the bundled
   Keycloak, at `https://<main-domain>/kc/`, in the realm your users sign in
   with:
   - Create a client `edumeet-stats` with *Client authentication* on (confidential).
     - Valid redirect URI: `https://<main-domain>/stats/auth/callback`
     - Valid post logout redirect URI: `https://<main-domain>/stats/auth/logout`
   - Give the client a client role `stats-viewer`.
   - Add a mapper of type *User Client Role* to the client's dedicated scope.
     Select the client `edumeet-stats`, set the token claim name to `roles`,
     and turn on *Add to ID token*.
   - Give the role `stats-viewer` to everyone who may open the dashboard.

   Then, in `stats/dashboard.env`, put a `#` before the two `AUTH_MODE` and
   `MGMT_URL` lines, and fill in the commented Keycloak lines:

   ```bash
   AUTH_PUBLIC_URL=https://<main-domain>/stats
   S3_PREFIX=<main-domain>/
   OIDC_ISSUER=https://<main-domain>/kc/realms/<realm>
   OIDC_CLIENT_ID=edumeet-stats
   OIDC_CLIENT_SECRET=<the client secret from the client's Credentials tab>
   OIDC_ALLOW_CLAIM=roles
   OIDC_ALLOW_VALUES=stats-viewer
   ```

   Signing in is not enough on its own: only users whose `roles` claim
   contains `stats-viewer` get in. Other providers work too. Use their issuer,
   and name a claim and the values of it that open the dashboard.

   With a private or self-signed CA ([certificates.md](certificates.md)), the
   dashboard trusts the certificate named by `NODE_EXTRA_CA_CERTS` in `.env`,
   from `certs/extra-ca/`, as the other services do. The file must be readable
   for everybody (mode 644): the dashboard runs as its own user, and ignores a
   file it cannot read, with a warning in its log.

3. Remove the `#` from these three lines in `.env`:

   ```bash
   COMPOSE_FILE=docker-compose.yml:docker-compose.stats.yml
   STATS_IMAGE=edumeet/edumeet-stats-dashboard:local
   MN_SAMPLES_PARAMS="--samplesStorePath /samples --samplesUploadUri 's3://observertc?endpoint=http://127.0.0.1:7070&region=us-east-1&credentialsEnv=STATS_S3'"
   ```

   `COMPOSE_FILE` makes every `docker compose` command in this directory use
   both files. `MN_SAMPLES_PARAMS` tells the media node to collect samples and
   where to upload them. The key comes from `stats/media-node.env`, never from
   the command line.

   **Parts.** With a media node newer than 4.2-20261127
   ([edumeet-media-node#62](https://github.com/edumeet/edumeet-media-node/pull/62)),
   add `--samplesPartMinutes 60`:

   ```bash
   MN_SAMPLES_PARAMS="--samplesStorePath /samples --samplesPartMinutes 60 --samplesUploadUri 's3://observertc?endpoint=http://127.0.0.1:7070&region=us-east-1&credentialsEnv=STATS_S3'"
   ```

   Each participant's samples are then uploaded every hour as
   `<participant>~<start>.jsonl`, instead of in one file when they leave.
   Room owners need this: without parts they see no calls. It also keeps the
   staging volume small. The dashboard must read parts
   ([edumeet-stats-dashboard#13](https://github.com/edumeet/edumeet-stats-dashboard/pull/13));
   an older one shows each part as a participant of its own. Any value from 5
   to 1440 minutes works; a session shorter than the value stays one file.

   **If you have a `docker-compose.override.yml`:** with `COMPOSE_FILE` set,
   compose no longer reads it by itself, and its settings would be dropped
   without a warning. Name it last:

   ```bash
   COMPOSE_FILE=docker-compose.yml:docker-compose.stats.yml:docker-compose.override.yml
   ```

   If your override replaces the media node's `command`, end that command with
   `${MN_SAMPLES_PARAMS:-}` as `docker-compose.yml` does, or the media node
   does not collect samples. Check the result with
   `docker compose config edumeet-media-node`.

   The image must be built with the sub-path `/stats`. To build it yourself
   (`main` must contain the sign-in you chose, see step 2):

   ```bash
   docker build --build-arg NEXT_PUBLIC_BASE_PATH=/stats \
     -t edumeet/edumeet-stats-dashboard:local \
     https://github.com/edumeet/edumeet-stats-dashboard.git#main
   ```

4. Tell the room server to send the domain and room name with each call, so
   calls are filed per domain and room. In `configs/server/config.json.template`:

   ```json
   "clientMonitoring": {
     "roomInfo": true,
     "obfuscateRoomName": false
   }
   ```

   Without `roomInfo`, every call is filed under `unknown-tenant/`, and the
   dashboard shows nothing. With `obfuscateRoomName: true`, rooms are filed
   under their random session id instead of their name.

5. Tell the clients to send samples. In `configs/app/config.js`:

   ```js
   obfuscateDisplayName: true,
   clientMonitor: {
     collectingPeriodInMs: 5000,
     samplingPeriodInMs: 5000,
   },
   ```

   `samplingPeriodInMs` must be a multiple of `collectingPeriodInMs`. With `0`
   (the default), clients send nothing.

6. Start:

   ```bash
   docker compose up -d
   docker compose restart proxy edumeet-room-server
   ```

   The proxy reads the `/stats` locations and the room server reads its
   configuration only when they start.

Check it: open `https://<main-domain>/stats`, sign in, and hold a short test
call. A participant's file appears about a minute after the participant
leaves. The call summary appears five minutes after the call is empty.

## Several domains

The media node files calls under the domain the room was joined on:
`<domain>/<room>/<call>/`. What the dashboard shows depends on the sign-in:

- **eduMEET accounts:** on each domain, `https://<domain>/stats` shows that
  domain's calls. Only the super administrators and that tenant's
  administrators and owners get in, and that tenant's room owners for their
  own rooms. Nobody sees another tenant's calls, not even by changing the
  address.
- **Keycloak:** the main domain's calls only (`S3_PREFIX`). Calls of other
  tenant domains are stored, and removed by the janitor, but this dashboard
  does not show them.

Calls of rooms the room server could not place are stored under
`unknown-tenant/`. Neither sign-in shows them.

## Limits

- **A participant's file is uploaded when the participant leaves**, or with
  parts at the end of each part. Calls in progress are not visible, or only
  up to the last finished part. Room owners see ended calls only.
- **Without parts, the staging volume grows with long sessions.** Until a
  participant leaves, the media node keeps their file in the `stats-staging`
  volume. At a 5-second sampling period that is about 7.5 MB per participant
  and hour, and tabs left open all day keep growing it; the file is read whole
  when it is uploaded. With parts, each file holds one part at most.
  The janitor removes staged files nobody has written to for an hour: uploads
  that failed, after `STATS_MAX_AGE_DAYS`, and oldest first while staging is
  over `STATS_STAGING_CAP_MB` (4096). It never removes a file that is still
  being recorded, so without parts staging can still grow past the cap; the
  janitor then says so in its log. For a hard limit, put the volume on a
  filesystem of its own. Watch its size:
  `docker system df -v | grep stats-staging`.
- **Long calls are kept whole.** The first parts of a call that ran for weeks
  stay until `STATS_MAX_AGE_DAYS` after its last upload: the dashboard needs a
  call's oldest file to decide what room owners may see.
- **Docker Compose 2.20.2 or newer** (tested with 2.26). The media node waits
  for the write gateway at start, up to about 10 seconds, and starts anyway
  when the gateway does not come up (`required: false`). Older versions do not
  know that setting. After a reboot,
  Docker starts the containers in no particular order; uploads left over from
  before then wait for the next media node start.
- **There is no search.** The dashboard lists calls per room. Open a room by
  its name.

## Files with secrets

`stats/` holds the gateway keys, the dashboard's session secret and, with Keycloak, its client
secret. It is ignored by git. Treat it like `.env` (see
[files with secrets](operations.md#files-with-secrets)).

## Turn it off

1. In `configs/app/config.js`, set `samplingPeriodInMs: 0`.
2. Put the `#` back on the three lines in `.env`.
3. Run:

   ```bash
   docker compose up -d --remove-orphans
   docker compose restart proxy
   ```

   `--remove-orphans` removes the stats services, which the compose files no
   longer name. `up` starts the media node again without the sample options.

The samples stay in two volumes until you remove them with `docker volume rm`:
`<project>_stats-samples` (uploaded calls) and `<project>_stats-staging` (files
of participants who had not left yet). Both hold personal data. `<project>` is
the name of the installation directory unless you set another; `docker volume ls`
shows them.

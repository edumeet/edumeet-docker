# Install the full Docker deployment

This deployment includes the client, room server, media node, management server,
PostgreSQL, Nginx, coturn and Keycloak. Login is optional. For the separate
deployment without management or login, see the
[minimal deployment guide](https://github.com/edumeet/edumeet#installation).
**Production warning:** the bundled Keycloak is for demonstration only; do not
use it as your production user database. See the
[authentication guide](authentication.md#production-warning) before configuring
login.

These instructions describe the current `main` branch. Check the configuration
for the version you deploy.

## Before you start

- Install Docker with Compose v2, curl, OpenSSL, `jq` and `ack`. On Debian or
  Ubuntu, `sudo apt install jq ack` installs the latter two; see the
  [Docker installation guide](https://docs.docker.com/engine/install/debian/)
  for Docker and Compose.
- Use two distinct domain names pointing to the server's public IP: one for the
  website and one for TURN. The existing recommendation is an 8-core server
  with 8 GB RAM, 100 GB storage and a 1 Gb/s network connection.
- Check the [firewall and NAT requirements](networking.md).

## Configure

```bash
git clone https://github.com/edumeet/edumeet-docker.git
cd edumeet-docker
./utils/run-me-first.sh
```

The interactive script requests domain names and administrator credentials,
generates secrets and a media-node certificate, and prepares configuration.
Review `.env` and the files in `configs/` before starting. The script can
modify existing configuration and secrets; back them up before rerunning it.

The script closes the installation directory to the other accounts of the host
(`chmod go-rwx .`) and `.env` to everyone but its owner. Keep it that way: see
[files with secrets](operations.md#files-with-secrets).

If the server is behind NAT, verify `LISTEN_IP`, `LOCAL_IP` and `EXTERNAL_IP`
instead of relying on automatically detected values. See
[networking](networking.md#addresses-and-nat). If you change `LISTEN_IP` after
running the setup script, regenerate the media-node certificate as described
there before starting the services.

## Set up certificates and start

Follow [certificates](certificates.md) to set up a trusted production
certificate or local HTTPS for testing. The included development script creates
a self-signed certificate, which browsers do not trust. For the included Let's
Encrypt flow, after DNS and firewall setup:

```bash
./utils/gen_cert.sh
docker compose up -d
docker compose ps
```

Open `https://<main-domain>/` and join the same room from two browsers or
devices. Check that they can hear and see each other. The management UI is at
`https://<main-domain>/mgmt-admin`; configure an identity provider as described
in [authentication](authentication.md) if login is needed.

For service status, logs, backups and troubleshooting, see
[operations](operations.md).

## Architecture

The [client](https://github.com/edumeet/edumeet-client) provides the web
interface, the [room server](https://github.com/edumeet/edumeet-room-server)
handles signaling, the [media node](https://github.com/edumeet/edumeet-media-node)
handles audio and video, and the
[management server](https://github.com/edumeet/edumeet-management-server)
provides managed rooms and authentication. Nginx connects the public endpoints
to the services.

The first diagram shows the web, signaling and management paths, the second
the audio, video and TURN paths, each with the default ports. Boxes with a
dashed border belong to the optional [call quality dashboard](stats.md).

```mermaid
flowchart TB
    user["Browser<br/>eduMEET web app"]

    subgraph proxy["Nginx proxy"]
        sni["TLS router<br/>by requested domain"]
        web["Website<br/>MAIN_DOMAIN"]
    end
    certbot["Certbot<br/>Let's Encrypt"]

    subgraph services["Compose network"]
        client["edumeet-client<br/>web app files"]
        room["edumeet-room-server<br/>signaling, rooms, peers"]
        mgmt["edumeet-management-server<br/>tenants, rooms, accounts, login"]
        kc["Keycloak<br/>OIDC identity provider"]
        tracker["Tracker<br/>file sharing"]
        dash["edumeet-stats<br/>dashboard (optional)"]
    end

    db[("PostgreSQL<br/>internal-only network")]

    user -->|"443/TCP<br/>HTTPS, WebSocket"| sni
    user -.->|"80/TCP<br/>redirect, certificate check"| web
    sni -->|"MAIN_DOMAIN<br/>4443"| web
    certbot -.->|certificates| web

    web -->|"/ → 80"| client
    web -->|"/socket.io → 8443"| room
    web -->|"/mgmt, /auth → 3030"| mgmt
    web -->|"/kc → 8443"| kc
    web -->|"/trackerURL → 8000"| tracker
    web -.->|"/stats → 3000"| dash

    room -->|"rooms, permissions<br/>3030"| mgmt
    mgmt -->|OIDC| kc
    mgmt -->|5432| db
    dash -.->|sign-in| mgmt

    classDef optional stroke-dasharray: 5 5
    class dash optional
    style proxy fill:none
    style services fill:none
```

```mermaid
flowchart TB
    user["Browser<br/>eduMEET web app"]

    subgraph proxy["Nginx proxy"]
        sni["TLS router<br/>by requested domain"]
        turntls["TURN over TLS<br/>MEDIA_DOMAIN"]
    end

    room["edumeet-room-server<br/>Compose network"]

    subgraph hostnet["Host network"]
        turn["coturn<br/>TURN relay"]
        media["edumeet-media-node<br/>mediasoup SFU"]
    end

    s3[("Sample storage, S3<br/>(optional)")]
    dash["edumeet-stats<br/>dashboard (optional)"]

    user ==>|"WebRTC audio and video<br/>40000-40249 UDP and TCP"| media
    user -->|"443/TCP<br/>TURN over TLS"| sni
    sni -->|"MEDIA_DOMAIN<br/>3479"| turntls
    turntls -->|3478/TCP| turn
    turn ==>|"relayed media<br/>from 50000-60000/UDP"| media
    room -->|"media control, TLS<br/>3000/TCP"| media

    media -.->|"statistics<br/>127.0.0.1:7070"| s3
    s3 -.->|7070| dash

    classDef optional stroke-dasharray: 5 5
    class s3,dash optional
    style proxy fill:none
    style hostnet fill:none
```

The [networking](networking.md) guide lists which ports must be open and how
to restrict the others; the [authentication](authentication.md) guide covers
the identity provider. The same diagrams are in the eduMEET
[architecture overview](https://github.com/edumeet/edumeet/blob/main/docs/architecture.md),
which also covers the minimal deployment.

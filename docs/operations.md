# Full Docker deployment: operations

Run these commands from the `edumeet-docker` directory.

## Status and logs

```bash
docker compose ps
docker compose logs
docker compose logs -f edumeet-room-server
```

Set `SERVER_DEBUG_LEVEL=debug` in `.env` for room-server application logs, or
`LOG_LEVEL=debug` for media-node and management-server application logs. Apply
the change with `docker compose up -d`. Library `*_DEBUG` variables are not a
substitute for these application log levels.

The access logs of the proxy and of the client container
(`docker compose logs proxy edumeet-client`) have the address of each request
without what follows `?`, and the `Referer` cut in the same way: sign-in and
meeting tokens travel there. The proxy's error log still has the full address
of a request that failed on its way to a service.

Lines written with `4.2-20261205-stable` or earlier have the full addresses.
Docker keeps them until the container is removed. The upgrade makes the client
container new. To remove the proxy's old lines as well, make its container new
once after the upgrade; this cuts running meetings for a moment, like the
restart in the upgrade steps:

```bash
docker compose up -d --force-recreate proxy
```

## Upgrading to a new release

Read the section of the release in the
[changelog](https://github.com/edumeet/edumeet/blob/main/CHANGELOG.md) first, and
the sections in between if you skip releases. They say what to check before and
after, and whether the database needs a backup.

```bash
cp -p .env .env.before-upgrade
git stash
git pull
git stash pop
grep ^TAG= .env
docker compose pull
docker compose up -d
docker compose restart proxy
```

- **`git stash` and `git stash pop`:** `.env` holds the values of your
  installation, and most releases change the shipped `.env` as well, at least
  `TAG`. A plain `git pull` therefore stops. `git stash` sets your changes aside
  and `git stash pop` puts them onto the new files.
- **`grep ^TAG= .env`** prints the release that will run. It should be the
  release you are upgrading to.
- **`docker compose restart proxy`:** the proxy reads
  `configs/proxy/nginx.conf.template` only when it starts, and
  `docker compose up -d` does not restart it for a changed template. The restart
  also makes it find the services that were just recreated.

If `git stash pop` reports a conflict in `.env`, you and the release changed the
same line, usually `TAG`. The file then has both versions between marker lines:

```
  <<<<<<< Updated upstream
  TAG=4.2-20261127-stable
  =======
  TAG=4.2-20261126-stable
  >>>>>>> Stashed changes
```

Keep the upper line, the one of the release, and delete the other line and the
three marker lines. Then finish with:

```bash
git reset -q .env
git stash drop
```

Your file from before the upgrade is `.env.before-upgrade`. It contains your
secrets; delete it when the upgrade is done.

## Files with secrets

Keys and passwords are in several files of the installation, not only in `.env`:

- `.env`: the admin passwords, the media secret, the signing key.
- `configs/mgmt/default.json`: the key that signs every login, the keys for
  invitations, the database password. Whoever reads it can sign in as anyone.
- `certs/` and `certbot/`: the TLS keys.
- `stats/`, if the [call quality dashboard](stats.md) is set up: its storage
  keys, session secret and, with Keycloak, its client secret.

`utils/run-me-first.sh` therefore closes the whole installation directory to the
other accounts of the host (`chmod go-rwx .`). The containers are not affected:
each gets its files mounted and reads them as before. Do not open the directory
again; give a second administrator access through `sudo` or a shared account.
A copy or backup of the directory needs the same care.

**Upgrading from `4.2-20261126-stable` or older:** the setup script used to write
the admin password into `configs/_mgmt_pwchange/202310300000000_migrate.ts`, and
it left the directory open. Put that file back before the
[upgrade steps](#upgrading-to-a-new-release), and close the directory after them:

```bash
git checkout configs/_mgmt_pwchange/202310300000000_migrate.ts
# the upgrade steps, from "cp -p .env .env.before-upgrade" on
chmod go-rwx .
```

The new file reads the password from the environment and contains no secret.
Without the first command, `git stash pop` reports a conflict in that file and
leaves both versions in it, the old one with the password. If that happened,
take the new file and finish:

```bash
git checkout HEAD -- configs/_mgmt_pwchange/202310300000000_migrate.ts
git reset -q
git stash drop
```

If other people have accounts on the host, treat the admin password and
the signing key as known to them: set a new password (below), create a new key
by running `utils/run-me-first.sh` again, and restart with `docker compose up -d`.
Everyone who is signed in then has to sign in again.

### Admin password

When the database is created, the management server gives its first user the
address and password of `MANAGEMENT_USERNAME` and `MANAGEMENT_PASSWORD` in
`.env`. The room server signs in with the same two values. To change the
password later:

```bash
docker compose exec -it edumeet-management-server yarn set-password <address>
```

Then write the new password to `MANAGEMENT_PASSWORD` in `.env` and run
`docker compose up -d` so that the room server uses it.

## Backup and restore

Back up the database **and** the configuration and secrets needed to use it:
`.env`, `configs/`, `certs/` and `certbot/conf/`. Store backups securely. In
particular, the invite encryption key is needed to decrypt saved SMTP/IMAP
credentials. Back up identity-provider data separately; this database dump
does not include it.

The bundled Keycloak service uses an H2 database in its container. The Compose
configuration now mounts this data at `/opt/keycloak/data` in the
`keycloak-data` volume, so it survives container replacement. The separate
`edumeet-db` PostgreSQL service is for the management server, not Keycloak.
The Compose service also applies a temporary workaround for CVE-2026-114938 by
disabling the JDK's AVX-512 Base64 optimization in Keycloak. Any
`JAVA_OPTS_APPEND` value in `.env` is preserved. Keep this workaround until the
Keycloak image includes a fixed JDK.
This persistence does not make the bundled Keycloak production-ready; see the
[production warning](authentication.md#production-warning).

**One-time migration when upgrading from `4.2-20261113-stable` or older:**
before the first `docker compose up -d` after pulling the updated Compose file,
copy the existing Keycloak data into the new volume. Otherwise, recreating the
container starts with an empty volume and the old realms, clients and local
users are lost. Run these commands from the deployment directory:

```bash
docker compose stop keycloak
docker cp -a edumeet-keycloak:/opt/keycloak/data ./keycloak-data-backup
docker compose create keycloak
docker cp -a ./keycloak-data-backup/. edumeet-keycloak:/opt/keycloak/data/
docker compose up -d
```

Check that your realm is present before deleting `keycloak-data-backup`.
Skip this migration if Keycloak uses an external database (`KC_DB` is set in
`.env`). Back up Keycloak data separately from the management database dump.

**From 4.1 or older,** two things differ:

- The old container is called `edumeet_keycloak`, with an underscore. In the
  second command, copy from `edumeet_keycloak:/opt/keycloak/data` instead.
- 4.1 ran Keycloak 25, and Keycloak 26 opens that database only with the user
  name and password Keycloak 25 gave it. Before `docker compose up -d`, add
  these two lines to `.env` and keep them there:

  ```bash
  KC_DB_USERNAME=sa
  KC_DB_PASSWORD=password
  ```

  They are Keycloak 25's fixed defaults for its built-in database, which is
  only reachable inside the container. Without them, Keycloak stops with
  `Wrong user name or password` and is restarted again and again.

Without this migration, Keycloak starts empty after the upgrade. A 4.1 release
that kept the data in `./keycloak-data` leaves it there; where the data was
inside the container, it is gone once the container is recreated.

### Database backup

For the default PostgreSQL user and database, create a custom-format dump:

```bash
docker compose exec -T edumeet-db pg_dump -U edumeet -Fc edumeet > edumeet.dump
```

Check that the command succeeds; a failed command can leave an incomplete
file. If you changed the database user or name, use your configured values.
This dump covers the `edumeet` database, not PostgreSQL roles, other databases
or identity-provider data. Older backups made with the README's `pg_dumpall`
command are plain SQL, not custom-format dumps, and need a different restore
procedure.

### Test a database backup

On a **separate test instance**, with a fresh database and the backup file
available, restore it using:

```bash
docker compose exec -T edumeet-db createdb -U edumeet edumeet_restore_check
docker compose exec -T edumeet-db pg_restore --exit-on-error --no-owner --no-acl \
  -U edumeet -d edumeet_restore_check < edumeet.dump
```

Inspect the restored data and test the application before relying on a backup.
The test restore uses the test user as owner and does not restore access
privileges. A production recovery needs a plan for roles, permissions,
configuration and any identity provider; it can overwrite data and has not
been verified by this test. Do not run these commands against production.

## Troubleshooting

| Symptom | Start by checking |
| --- | --- |
| Website unavailable | DNS, proxy status and logs, and ports 80/443 in [networking](networking.md). |
| Certificate errors | Both domain names, the proxy certificate and the [certificate guide](certificates.md). |
| Browser shows a certificate error without a way to continue, or changes `http://` to `https://` for another service on the same host name | The proxy sends an HSTS header; see [HTTPS only (HSTS)](certificates.md#https-only-hsts). |
| Page loads but media fails | The announced public IP, media ranges, NAT forwarding and media-node logs. |
| Login fails | Tenant FQDN, identity-provider configuration and [authentication](authentication.md). |

## Stop or uninstall

`docker compose down` stops and removes this project's containers and networks.
`docker compose down --volumes` also deletes its volumes, including the
management database and Keycloak's realms and users. Use it only after backing
up anything you need. Docker-wide prune commands can remove unused resources
from other projects.

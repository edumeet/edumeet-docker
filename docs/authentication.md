# Full Docker deployment: authentication

The stack can run unmanaged rooms without login. To use managed rooms and
identity-provider login, configure the management server and an OpenID Connect
(OIDC) provider. The included Keycloak service can act as a provider; other
OIDC-compatible providers can also be used.
For federated login with discovery, the existing deployment guidance suggests
SATOSA as an identity-provider gateway.

## Production warning

> **Do not use the bundled Keycloak service as your production identity
> provider or user database.** It is included to demonstrate user management
> and OIDC integration in the eduMEET Docker environment, not as a
> production-ready identity deployment. If production accounts will rely on
> Keycloak, deploy and operate your own production-ready Keycloak service
> separately, with appropriate security hardening, durable storage, backups,
> monitoring, upgrades and availability. Operating a production identity
> provider is outside the scope of the eduMEET project.

## Initial setup

1. Sign in to `https://<main-domain>/kc/` and set up a Keycloak realm and
   confidential client, or prepare another OIDC provider. See the
   [Keycloak setup guide](https://github.com/edumeet/edumeet-management-server/wiki/Keycloak-setup-(OAuth-openid-connect)).
   The administrator is `KEYCLOAK_ADMIN` with `KEYCLOAK_ADMIN_PASSWORD` from
   `.env`, which `utils/run-me-first.sh` asks for. Keycloak creates this account
   on its first start only, as a temporary administrator: create a permanent
   administrator in the `master` realm and delete the temporary one. Changing the
   two values later does not change any account. Keycloak logs that these two
   variable names are deprecated; they still work. Then limit wrong passwords
   for administrators, see
   [Wrong passwords at Keycloak's administrator sign-in](#wrong-passwords-at-keycloaks-administrator-sign-in).
2. Sign in to `https://<main-domain>/mgmt-admin/` with the management
   administrator credentials configured during installation.
3. Create a tenant and its FQDN. Configure its OIDC provider using the
   provider's discovery URL and **Update Parameters from URL**, or enter the
   endpoints and client credentials manually. For Keycloak the discovery URL is
   `https://<main-domain>/kc/realms/<realm>/.well-known/openid-configuration`;
   use the client ID as the key and the Keycloak client secret as the secret.
   The tenant FQDN must match the domain users visit.
4. Sign out and test login through the configured tenant domain. Create a room
   in the management UI and join it.

Use unique, strong credentials; do not reuse example credentials in an exposed
deployment. Provider secrets belong in the management configuration, not in
public documentation.

For the default Docker setup, register
`https://<main-domain>/mgmt/oauth/tenant/callback` as an allowed redirect URI
at the provider. If you configure a different redirect URI, it must match
there and in the tenant's OAuth settings. For an identity provider on a
private network, the management server needs its hostname explicitly allowed
in `oauthPrivateHosts`; only allow hosts you trust.

Provider screens and field labels vary. Use the callback URI above and the
provider's current discovery metadata or endpoint values.

## Example realm

`configs/kc/dev.json` is an example realm `dev` with the confidential client
`edumeet-dev-client`. The stack does not import it. `utils/run-me-first.sh`
sets the addresses in it to your main domain. To use it, create a realm in the
Keycloak admin console and select the file as resource file. Keycloak generates
the client secret; it is under the client's `Credentials` tab. The realm has no
users: create your own. The file has no keys either: Keycloak generates the
realm's keys when it creates the realm.

### An installation that has the old example realm

Up to 4.1 the stack imported `configs/kc/dev.json` automatically, and until
`4.2-20261127-stable` the file had a user `edumeet` with the password
`edumeet`, a client secret that is public in this repository, and `*` as
allowed redirect address. Anyone can sign in to such a realm as `edumeet`, and
a sign-in link with a foreign redirect address sends the visitor's sign-in code
to that address. A new release does not change a realm that is already in
Keycloak.

Your Keycloak has a realm made from this file if it has a client
`edumeet-dev-client` (by default in the realm `dev`; in the admin console,
select the realm and open `Clients`). Do steps 1 to 3 even if you changed or
deleted the user `edumeet`: the secret and the redirect addresses stay as the
file set them.

1. Under `Clients`, `edumeet-dev-client`, `Credentials`, regenerate the client
   secret, and enter the new one as `Client Secret` of every tenant that uses
   this client in `/mgmt-admin`.
2. In the client's settings, set `Valid redirect URIs` to
   `https://<main-domain>/mgmt/oauth/tenant/callback`, `Valid post logout
   redirect URIs` to `https://<main-domain>/auth/logout-close`, `Web origins`
   to `https://<main-domain>`, and turn off `Direct access grants`. A tenant
   whose `Redirect URI` (`redirect_uri`) in `/mgmt-admin` is on another domain
   needs its callback and `https://<that-domain>/auth/logout-close` added to
   the two lists. Without the logout address, signing out ends on Keycloak's
   error page "Invalid redirect uri". A management server older than this
   release sends users of a tenant with an empty `Redirect URI` back to a
   relative address, which Keycloak refuses too: fill in that tenant's
   `Redirect URI` with `https://<main-domain>/mgmt/oauth/tenant/callback`, or
   update.
3. Under `Realm settings`, `Security defenses`, turn on brute force detection.
4. If the realm has the user `edumeet` (`Users`), delete it. To check without
   the console, sign in at `https://<main-domain>/kc/realms/dev/account/` as
   `edumeet` with the password `edumeet`.
5. In `/mgmt-admin`, look for a user with the e-mail address
   `edumeet@edumeet.edumeet`. One exists if someone signed in with the account
   through a tenant; delete it and check the rooms and rights it had.

A client you set up by copying this example's settings needs steps 1 to 3 as
well.

The realm comes back if you restore Keycloak data saved before these steps,
such as `./keycloak-data` of a 4.1 installation or `keycloak-data-backup` from
the [migration to the data volume](operations.md#backup-and-restore). Repeat
the check after a restore.

### A realm made from the example file up to 4.2-20261205-stable

Until `4.2-20261205-stable` the file also had the realm's keys: the private
key that signs the realm's tokens, the private key for encryption, an HMAC
secret and an AES secret. Keycloak took them over at import, so every realm
made from the file has the same keys, and they are public in this repository.
Anyone can sign tokens that such a realm accepts. This also holds for a realm
that went through the steps above.

Your realm has these keys if
`https://<main-domain>/kc/realms/dev/protocol/openid-connect/certs` (with your
realm's name, if it is not `dev`) lists the key ID
`p0-BdvXTALzHqvAULuKDkHvaFHGe2-AQbbWNiRKWFcY`. Give the realm new keys in the
admin console, under `Realm settings`, `Keys`, `Providers`:

1. Add a provider of each of the kinds `rsa-generated`, `rsa-enc-generated`
   and `aes-generated`, each with a priority above 100. Add one of the kind
   `hmac-generated` too if the list has no `hmac-generated-hs512`.
2. Delete the four old providers: the ones named `rsa-generated`,
   `rsa-enc-generated`, `hmac-generated` and `aes-generated` that have
   priority 100. A provider you added in step 1 can have the same name; it has
   the higher priority and stays. Keep `hmac-generated-hs512` if it is there:
   Keycloak made it itself.
3. Open the address above again: the key ID must be gone.

Users who are signed in may have to sign in again. Their sessions go on in a
realm that has `hmac-generated-hs512`, because that key stays. The client
secret and the tenants' settings in `/mgmt-admin` stay as they are.

Old Keycloak data brings the old keys back, as it does the realm: repeat the
check after a restore. If you keep a copy of `configs/kc/dev.json` or an export
of your realm for a later import, remove the `org.keycloak.keys.KeyProvider`
block from it.

## Address of the bundled Keycloak

The bundled Keycloak uses `https://<main-domain>/kc` as its own address in its
pages, in the e-mails it sends and in its tokens. It does not take the address
from the `Host` header of a request, which the sender chooses. `KC_HOSTNAME` and
`KC_HOSTNAME_STRICT` in `docker-compose.yml` set this, and the proxy passes the
main domain on to Keycloak for every request under `/kc`.

If Keycloak is reached under another address, set `KC_HOSTNAME` in `.env` to
that address as a full URL, for example `https://keycloak.example.com/kc`.

**Upgrading from `4.2-20261126-stable` or older:** an older `.env` has the
lines `KC_HOSTNAME_STRICT='false'` and `KC_HOSTNAME_STRICT_HTTPS='false'`. They
no longer have an effect; delete them. Before, Keycloak answered under every
name the proxy serves, such as the domain of a tenant. It now sends everyone to
the main domain. If a tenant's provider settings use a discovery URL under
another name, change it to the main domain and use **Update Parameters from
URL** again. Restart the proxy after the upgrade (`docker compose restart proxy`),
as the [upgrade steps](operations.md#upgrading-to-a-new-release) do: it reads its
template only when it starts.

## Visitor addresses in Keycloak

Keycloak records the visitor's address in its events and sessions.
`KC_PROXY_HEADERS=xforwarded` in `.env` makes it take that address from the
first entry of the `X-Forwarded-For` header. The proxy sets this header for
every request under `/kc` and replaces any value the visitor sent. Without
`KC_PROXY_HEADERS`, Keycloak records the proxy's address for every visitor.

If you run Keycloak behind a reverse proxy of your own instead, that proxy must
also set `X-Forwarded-For` itself (in nginx:
`proxy_set_header X-Forwarded-For $remote_addr;`) and not append to the header
the visitor sent (`$proxy_add_x_forwarded_for`). Otherwise the visitor chooses
the address Keycloak records. If your proxy cannot do that, remove
`KC_PROXY_HEADERS`.

**Upgrading from `4.2-20261127-stable` or older:** `.env` had the lines
`PROXY_ADDRESS_FORWARDING='true'` and `KC_PROXY="edge"`. The Keycloak 26
images of the 4.2 releases do not use them; for `KC_PROXY` they only log
`Hostname v1 options [proxy] are still in use`. The upgrade steps replace them
with `KC_PROXY_HEADERS`; afterwards check that `.env` no longer has them.
Restart the proxy as the upgrade steps do: only the new template sets
`X-Forwarded-For` for `/kc` itself. If your template is a copy of your own or
has further locations under `/kc`, set the header there as the shipped template
does, or remove `KC_PROXY_HEADERS` from `.env`.

## Check login

In a private browser window, visit the tenant domain and sign in with a
dedicated test account. Confirm that the provider redirects back, the account
is signed in, and sign-out works. Do not use the management super-admin as an
OIDC test account.

Browser automation should wait for the provider and login state rather than a
fixed delay. Avoid passing passwords on command lines, where other local users
or shell history may expose them; protect screenshots and logs that could
contain account information. Certificate-bypass flags are for isolated test
environments only.

## Wrong passwords at Keycloak's administrator sign-in

Keycloak does not limit wrong passwords in its `master` realm, the realm of
its administrators, and the proxy serves that realm's sign-in at `/kc` to
everyone. Without a limit, anyone can try passwords for an administrator
account as fast as Keycloak answers.

Turn the limit on once. It is stored in Keycloak's data, so it stays through
restarts and upgrades. An installation that is already running needs this step
too. Either way works:

- In the admin console, select the realm `master`, then `Realm settings`,
  `Security defenses`, `Brute force detection`, choose `Lockout temporarily`
  and save.
- Or run this from the `edumeet-docker` directory, with the name of a Keycloak
  administrator. It asks for the password:

  ```bash
  docker compose exec keycloak /opt/keycloak/bin/kcadm.sh update realms/master \
    -s bruteForceProtected=true --no-config \
    --server http://localhost:8080/kc --realm master --user <administrator>
  ```

With Keycloak's values for the rest, two wrong passwords within a second lock
the account for a minute, and so do 30 wrong passwords in a row, for longer
each time and at most 15 minutes. A single wrong password does not.

While someone keeps trying passwords for an administrator's name, that
administrator cannot sign in either, also not with the command above. The lock
ends by itself when the attempts stop. The name is the one you chose at
installation, not a published one.

A realm you create yourself has no limit either until you turn it on in the
same place. The example realm comes with it turned on.

## Proxy and login throttling

The management server limits failed password logins. This applies to the
super-admin form and the room server's management login.

- **Per client address:** after 10 failures in 15 minutes, that address
  receives HTTP 429 for 15 minutes. An IPv6 /64 counts as one address. Attempts
  that are still being checked count too, so a burst sent at once gets no more
  than 10 tries.
- **Per account, for accounts with the super-admin or edumeet-server role:**
  10 failures in 15 minutes from all addresses together, then password logins
  to that account are refused for 15 minutes. Other accounts have no limit of
  their own, because such a limit would let anyone who knows an e-mail address
  keep its owner out.

Room servers are not held to the account limit, so an attack on the service
account cannot stop them from signing in. Private addresses are always left
out, which covers the room server of this stack. If room servers reach the
management server from public addresses, set `ROOM_SERVER_ADDRESSES` in `.env`
to their IP addresses or CIDR ranges, comma separated. A wrong entry stops the
management server at start.

While a super-admin account is under attack, its owner is refused too when
signing in from a public address that is not listed. Failures are logged at
`warn`; successful logins are not counted. The counts are kept in memory, so a
restart of the management server clears them.

In this Docker stack the management server runs behind Nginx, so
`TRUST_PROXY=true` is set in `.env` by default. With it enabled, the server
uses the rightmost `X-Forwarded-For` address supplied by the proxy; otherwise
it uses the TCP peer. Keep the proxy and trust configuration aligned so the
throttle sees the client IP. If the management server is exposed directly
without a trusted proxy, set `TRUST_PROXY=false`; otherwise a client can spoof
the forwarded address.

For certificate requirements, see [certificates](certificates.md).

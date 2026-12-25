# NAS

every app is one `nas.apps.<name>` block in [`services/`](services/)

- web UIs need a manual [first setup](#first-setup)
- [`configuration.nix`](../../hosts/NAS/configuration.nix) enables the apps

## `nas` command

run `nas` in a terminal to browse apps, logs and shells. pipes get a plain table

```sh
nas | less
nas logs <app> --follow
sudo nas sh <app>
sudo nas restart <app>
```

- the state comes from systemd, not from the app answering requests
- `logs` reads the host journal for the app slice
  - for services inside an nspawn guest use `journalctl --machine=<app>`
- for native apps, `sh` uses the app account and network namespace, but not the filesystem sandbox
- `restart` includes the network namespace and writable storage mounts in one systemd transaction

## attack surface

from `nix/`, load the private NAS config with the current checkout

```sh
nix repl --option eval-cache false --override-input public "path:$PWD" "$HOME/Projects/infra#nixosConfigurations.NAS"
```

- `nr --argstr configurationName NAS` loads only the public config
- the queries show the config, not live listeners, Docker labels or WAN forwarding on the router

apps by zone, TCP and UDP forwards, then direct clients and host accounts

```nix
apps = lib.filterAttrs (_: a: a.enable) config.nas.apps
:p lib.groupBy (name: apps.${name}.zone) (builtins.attrNames apps)
byApp = get: lib.filterAttrs (_: xs: xs != []) (lib.mapAttrs (_: a: get a) apps)
:p byApp (a: a.ports.tcp)
:p byApp (a: a.ports.udp)
:p lib.splitString "\n" config.networking.nftables.tables.nas-ports.content
:p byApp (a: a.allow)
:p lib.filterAttrs (_: users: users != {}) (lib.mapAttrs (_: a: a.allowUsers) apps)
:p lib.splitString "\n" config.networking.nftables.tables.nas-access.content
:p lib.splitString "\n" config.networking.nftables.tables.nas-bridge.content
```

Traefik rules and targets, then routers without Authelia

- other middleware or the app can still require a login

```nix
http = config.services.traefik.dynamicConfigOptions.http
targets = lib.mapAttrs (_: s: lib.concatMapStringsSep ", " (b: b.url) s.loadBalancer.servers) http.services
:p lib.mapAttrs (_: r: "${r.rule} -> ${targets.${r.service} or r.service}") http.routers
middlewares = lib.mapAttrs (_: r: r.middlewares or []) http.routers
:p lib.filterAttrs (_: ms: !(builtins.elem "authelia@file" ms)) middlewares
```

host and guest firewalls, then the modules that open a TCP port on the host

```nix
fw = config.networking.firewall
ports = f: { inherit (f) allowedTCPPorts allowedUDPPorts allowedTCPPortRanges allowedUDPPortRanges; }
:p ports fw
:p { inherit (fw) enable interfaces trustedInterfaces; }
:p lib.mapAttrs (_: guest: ports guest.config.networking.firewall) config.containers
:p map (d: d.file) (builtins.filter (d: builtins.elem 22000 d.value) options.networking.firewall.allowedTCPPorts.definitionsWithLocations)
```

## add an app

1. define [`nas.apps.<name>`](apps/default.nix) in a service module
2. set `nas.apps.<name>.enable = true;` on the host

- prefer a [native service](services/syncthing.nix) if its version can read the existing data
  - if the service name differs from the app name, set `units`
  - if a native app needs no private state, set `dataDir = null;` to skip directory creation
  - the default `moderate` profile keeps the host filesystem visible, `strict` hides paths outside the bind mounts
- use [`container`](services/tubesync.nix) for Podman if the app needs a specific image or a newer version than nixpkgs offers
- use [`nspawn.config`](services/browser-node.nix) for a separate NixOS guest
  - the guest inherits the host `system.stateVersion` by default
  - it uses the host app UID and GID and mounts `dataDir` at `/var/lib/<name>/` for writes
  - `hardening.gpu` supplies the devices, graphics drivers and membership in `video` and `render`
- Nextcloud AIO manages its own Docker containers outside the registry

### names and ownership

- the app name sets the default `dataDir` and the last IP octet, new apps do not renumber existing ones
- `share the same zone/ip` → two names hash to the same address → set `ip` on the new app only
- to rename an app with data, set `ip` and `dataDir` to the old values, then its files keep their owner
  - a new `zone` or `ip` changes the UID
  - to drop the old values, [move the data](#move-the-data-of-an-app)
- keep private state in `dataDir`, use `storage` for shared paths relative to `nas.storageDir`
- `rw` is enough to write to shared storage, do not change ownership on disk
  - to mount it at another path in the app, bind [`app.storageSources`](services/jellyfin.nix) instead of the raw path

### move the data of an app

for a new name without the old `ip` and `dataDir`, or for a new `zone`

- Podman apps can own files as other users of the image, and `chown` below skips them
  - when you rename such an app, keep the old `ip` and skip steps 4 and 5
  - do not move it to another `zone` this way

1. in the REPL, read `config.nas.apps.<new>.uid` of the new config
2. stop the app and take its old UID

   ```sh
   stat --format=%u /tank/apps/<old>/
   sudo systemctl stop "$(jq --raw-output '."<old>".slice' /etc/nas/apps.json)"
   ```

3. move the directory before the deploy, the registry creates an empty one otherwise

   ```sh
   sudo mv --no-target-directory /tank/apps/<old>/ /tank/apps/<new>/
   ```

4. change the owner

   ```sh
   sudo chown --recursive --no-dereference --from=<old-uid> <new-uid> /tank/apps/<new>/
   ```

5. change the group, the GID equals the UID

   ```sh
   sudo chown --recursive --no-dereference --from=:<old-uid> :<new-uid> /tank/apps/<new>/
   ```

6. deploy

### network access

[the firewall](apps/ports.nix) blocks new connections to apps on either bridge by default, even from the host or a peer on the same bridge

- replies and calls within one network namespace need no rule
- the bridges use static IPv4 addresses, the filter drops IPv6 from the guests
- `route.port` lets Traefik reach that TCP port when `nas.edge.enable` is set
  - Authelia checks HTTP requests by default
  - for a second port, set `app` and `port` on a separate `nas.edge.routes.<name>` entry, a `target` URL grants no access
  - with Prometheus enabled, Alloy probes every route and CrowdSec once a minute
  - `nas.logging.hostAlerts` reports an app that gives no answer or a 5xx for 5 minutes
- `ports.tcp` and `ports.udp` publish ports on the IPv4 addresses of the NAS, not on the app address
  - `{ host = 22222; app = 22; }` keeps port 22 for the host
  - publishing a backend bypasses Traefik and Authelia, do not publish a port that trusts proxy headers
- `grafana.allow = [ "loki:3100" ];` lets Grafana connect to Loki over TCP, not the reverse
  - use the destination port after DNAT: [Hermes](services/hermes.nix) needs `omniroute:20128` even when it uses the published port
  - the filter checks the source interface and IP for bridge clients, the socket UID for host clients
- `scrutiny.allowUsers.root = [ 8080 ];` grants all processes under that host account direct access to one TCP port
  - the account needs a fixed UID
- `zone = "host"` uses the host firewall instead of `ports`
  - bind a routed server only to `app.address`: the filter covers the declared loopback sockets, not every listener on the host
- `trusted` keeps access to the host and LAN
- [`untrusted`](apps/untrusted.nix) can use DNS on the router and reach the internet, not the host or private networks
  - guests use the host Nix daemon: while this zone exists, fixed-output builds on the host cannot fetch from the LAN or localhost either
- nspawn opens the guest ports these rules need
  - keep guest names to 12 bytes so systemd does not hash the interface name

## Podman

- Podman needs an existing source for each bind mount
  - end directory sources under `dataDir` with `/` so the registry creates them
  - create file sources separately before startup
- apply [patches](apps/podman.nix) to image files, not persistent volumes
  - the patcher strips the first path component and works from the image working directory
  - if you use `patches` or `postPatch`, omit `container.entrypoint` and put the full command in `container.cmd`
  - `/bin/sh` runs the patches in order, then `postPatch`, then the app
  - a failed patch stops startup

### updates

- normal starts use `pull = "missing"` so a registry outage does not block a cached image
- `autoUpdate` defaults to true only for registry images with `:latest` or `:stable`
  - include the registry in the image name
- `sudo podman auto-update --dry-run` shows pending updates without a restart
- the daily timer restarts only apps whose image digest changed
- after each successful run, the service prunes dangling images across all of rootful Podman, even without updates

## secrets

`edge-env` in `nix/secrets/hosts/NAS.yaml` holds one `NAME=value` per line

- [Traefik](edge.nix): `HOST_EMAIL` for ACME, `PROVIDER_NAME=ipv64` and `IPV64_API_KEY` for DNS challenges
- [CrowdSec](services/crowdsec.nix): a random `BOUNCER_KEY_TRAEFIK` without quotes
  - the registration script reads the literal value and skips an existing `traefik-bouncer`
- [Authelia](services/authelia.nix): separate `AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET`, `AUTHELIA_SESSION_SECRET` and `AUTHELIA_STORAGE_ENCRYPTION_KEY`
  - each missing value falls back to `AUTHELIA_SECRET`
  - restore the original encryption key with the database
- the LDAP admin password stays outside `edge-env`, in `lldap/admin-password`
- the Scrutiny token stays outside SOPS, in `/tank/apps/scrutiny/influx.env` at `root:root` with mode `0600`
  - `SCRUTINY_WEB_INFLUXDB_TOKEN=<scrutiny-token>` without the `Token` prefix
  - an empty or missing file stops both Scrutiny and its collector from starting

## first setup

> imperative 👎

LLDAP goes first, the other apps take accounts from it. `<fqdn>` is `networking.fqdn`

### [LLDAP](services/lldap.nix)

1. sign in as the LDAP admin at `https://lldap.<fqdn>`
2. create accounts under **Users**

### [Nextcloud](services/nextcloud.nix)

1. for Talk, forward `3478` TCP and UDP in the router
   - AIO publishes it from its own container, so the queries above do not show it
2. at `https://aio-cloud.<fqdn>` enter `cloud.<fqdn>`
3. set the timezone
4. install the optional apps except ClamAV and Docker Socket Proxy
5. set the backup location to `/tank/storage/backups/dirs/nextcloud/`
   - save the generated password separately
6. at `https://cloud.<fqdn>` > **Apps > Disabled apps** enable `External storage support` and `LDAP user and group backend`
7. in **Administration settings > External storage** add **Storage > Local > None** > `/tank/storage/`
   - select **All users** only if every Nextcloud account should see the share
8. connect LDAP in **Administration settings > LDAP/AD integration** by the [LLDAP guide](https://github.com/lldap/lldap/blob/main/example_configs/nextcloud.md)
9. return to AIO and create the first backup
   - AIO excludes external storage by default, back up `/tank/storage/` separately

### [Jellyfin](services/jellyfin.nix)

1. at `https://media.<fqdn>` install **Dashboard > Plugins > Catalog > LDAP Authentication**
2. restart Jellyfin
3. in **Dashboard > Plugins > LDAP Authentication** set the server to `lldap:3890`, the rest is in the [LLDAP guide](https://github.com/lldap/lldap/blob/main/example_configs/jellyfin.md)
4. enable **Dashboard > Networking > Allow remote connections to this server**
5. in **Dashboard > Libraries > Add Media Library** select folders under `/data/`, not the host paths

### [Home Assistant](services/home-assistant.nix)

returns `400` through Traefik until it trusts the proxy

- it ignores changes to `http:` in `configuration.yaml` after the [one-time migration](https://www.home-assistant.io/integrations/http/#migrating-from-yaml)

1. bypass Traefik with `ssh -N -L 8123:home-assistant:8123 NAS`
2. open `http://127.0.0.1:8123/` > **Settings > System > Network > HTTP server > Reverse proxy**
3. enable **Trust X-Forwarded-For**
4. add only `10.100.0.1` to **Trusted proxies**
5. click **Save and restart**
6. confirm through Traefik within 5 minutes or Home Assistant reverts the change
7. in **Settings > System > Network > Home Assistant URL > Internet** set `https://home.<fqdn>`

### [Immich](services/immich.nix)

> [!WARNING]
> the site is public right after the deploy, and whoever signs up first becomes the admin

1. create the first admin right after the deploy, or before you open public access
2. in **Administration > Settings > Video Transcoding Settings > Transcode Policy** select **Don't transcode any videos**
3. in **Administration > External Libraries > Create Library** select the owner
4. in **Folders** add `/tank/storage/data/media/` ([guide](https://docs.immich.app/features/libraries/))
   - use the host path from `nas.immich.mediaDir`
5. select **Scan**
6. in **Administration > Settings > External Library** enable **Library Watching** and **Periodic Scanning**
7. for the directory tree, enable **Account Settings > Features > [Folders](https://docs.immich.app/features/folder-view/)**

- [hide albums from the timeline](https://github.com/immich-app/immich/discussions/5158)

albums from folders come from [`immich-album-creator`](https://github.com/Salvoxia/immich-folder-album-creator#creating-an-api-key)

1. as the library owner, open **Account Settings > API Keys > New API Key**
2. grant `asset.read`, `user.read`, `album.read`, `album.create`, `album.update` and `albumAsset.create`
3. save only the key in `/tank/apps/immich-album-creator/api-key`, owner `immich-album-creator`, mode `0600`
4. after the scan, wait for the next hour or run

   ```sh
   sudo podman exec --env UNATTENDED=1 immich-album-creator /script/immich_auto_album.sh
   ```

### [Forgejo](services/forgejo.nix)

1. open `https://git.<fqdn>` first, the first account to sign in through Authelia becomes the admin
2. to back up a repository, choose **New migration > GitHub** and check **This repository will be a mirror**
3. to clone over SSH, add the key in **Settings > SSH / GPG keys**

### [Hermes](services/hermes.nix)

1. on the NAS, enter the guest as `hermes` so the gateway can read the credentials

   ```sh
   sudo machinectl shell --setenv=HERMES_HOME=/var/lib/hermes/.hermes --setenv=HERMES_MANAGED=false hermes@hermes /bin/sh
   ```

2. run `hermes gateway setup`
   - skip gateway service installation in the wizard, NixOS manages `hermes-agent`
3. run `hermes model`

## troubleshooting

- Home Assistant returns `400` behind Traefik → it does not trust the proxy → [first setup](#home-assistant)
- Syncthing returns `403` at startup → the GUI still checks the `Host` header → wait for `syncthing-init.service`
- `217/USER` after a deploy-rs rollback → old accounts can coexist with new units → compare the profile and active system before reboot
  - deploy-rs wraps the system: compare the targets of `init`, `sw` and `etc` under `/nix/var/nix/profiles/system/` and `/run/current-system/`
- QEMU swaps despite a limit on `nix build` → the daemon starts QEMU in another cgroup → limit the driver itself as below

## checks

run one VM test at a time from `nix/`

```sh
(
  driver=$(systemd-run --user --scope --property=MemoryMax=8G --property=MemorySwapMax=0 \
    timeout 1200 nix build --no-link --print-out-paths --option eval-cache false \
    --option builders '' --option max-jobs 1 --option cores 4 .#checks.x86_64-linux.nas-hardening.driver) || exit 1
  cd "$(mktemp --directory)" || exit 1
  systemd-run --user --scope --property=MemoryMax=8G --property=MemorySwapMax=0 \
    timeout --kill-after=20 900 "$driver/bin/nixos-test-driver"
)
```

#? run the generated entrypoints on fixtures, without the upstream images or NAS secrets
{ pkgs, self }:
let
  inherit (pkgs) lib;
  nas = self.nixosConfigurations.NAS;
  containers = nas.config.virtualisation.oci-containers.containers;
  inherit (containers) lampac quartz;
  noTelegram =
    (nas.extendModules {
      modules = [ { nas.lampac.telegram.enable = false; } ];
    }).config.virtualisation.oci-containers.containers.lampac;
  source =
    c: target:
    lib.head (lib.splitString ":" (lib.findSingle (lib.hasSuffix ":${target}:ro") null null c.volumes));
  start = c: source c "/run/nas-patch/start.sh";
  dashPatch = "/run/nas-patch/0-lampac-watchtogether-dash.patch";
  watchTogether = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/lampac-nextgen/lampac/1.93.2/Modules/WatchTogether/web/index.html";
    hash = "sha256-WkIp9jx/wZoo3APqeJ9kZGn1xNhPMOAKIuaIIA/dsrI=";
  };
in
assert lampac.entrypoint == "/bin/sh";
assert
  lampac.cmd == [
    "/run/nas-patch/start.sh"
    "/usr/share/dotnet/dotnet"
    "Core.dll"
  ];
assert quartz.entrypoint == "/bin/sh";
assert
  quartz.cmd == [
    "/run/nas-patch/start.sh"
    "nginx"
    "-g"
    "daemon off;"
  ];
assert !(lib.any (lib.hasSuffix ":/usr/src/app/quartz/") quartz.volumes);
assert lib.elem "${nas.config.nas.storageDir}/sync/notes/public/:/vault/:ro" quartz.volumes;
assert source noTelegram dashPatch == source lampac dashPatch;
assert !(lib.any (lib.hasSuffix "-lampac-telegram-token.patch:ro") noTelegram.volumes);
assert containers.browser.entrypoint == null;
pkgs.runCommand "nas-apps-patches"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.nodejs
      pkgs.yq-go
    ];
  }
  ''
    mkdir --parents module/LampaWeb/plugins module/WatchTogether/web module/TorrServer data/ts
    ln --symbolic ${source lampac "/run/nas-patch/patch"} patch
    ln --symbolic ${source lampac dashPatch} ${baseNameOf dashPatch}
    ln --symbolic ${source lampac "/run/nas-patch/1-lampac-telegram-token.patch"} 1-lampac-telegram-token.patch
    substitute ${start lampac} start.sh \
      --replace-fail /run/nas-patch/ "$PWD/" \
      --replace-fail /lampac/ "$PWD/" \
      --replace-fail /run/secrets/ "$PWD/"
    substitute ${start noTelegram} disabled.sh \
      --replace-fail /run/nas-patch/ "$PWD/" \
      --replace-fail /lampac/ "$PWD/"

    player=module/WatchTogether/web/index.html
    install --mode=0644 ${watchTogether} "$player"
    printf '%s\n' '{"BitTorr":{"CacheSize":43}}' > module/TorrServer/settings.json
    printf '%s\n' '{"enable":false,"keep":123}' > module/WatchTogether/manifest.json
    sh disabled.sh true
    jq --exit-status '.BitTorr | .CacheSize == 43 and .PeersListenPort == 6881' module/TorrServer/settings.json
    jq --exit-status '.enable and .keep == 123' module/WatchTogether/manifest.json

    mv "$player" disabled.html
    install --mode=0644 ${watchTogether} "$player"
    plugins=module/LampaWeb/plugins
    printf '%s\n' 'test_bot' > bot-username
    printf '%s\n' '{"BitTorr":{"CacheSize":80}}' > data/ts/settings.json
    touch data/ts/TorrServer-linux
    cat > "$plugins/telegram_auth_gate.js" <<'JS'
    var CONFIG = { botUsername: '{botUsername}', serviceName: '{serviceName}' };
    function urlFor(url) {
        var uid0 = Lampa.Storage.get(CONFIG.lsUidKey, ''');
        if (uid0) url = Lampa.Utils.addUrlComponent(url, 'uid=' + encodeURIComponent(uid0));
        url = Lampa.Utils.addUrlComponent(url, 'token={token}');
        return url;
      }
    JS
    sh start.sh sh -c 'test "$1" = "two words"' fixture 'two words'
    cmp disabled.html "$player"
    if cmp --silent ${watchTogether} "$player"; then exit 1; fi
    jq --exit-status '.BitTorr | .CacheSize == 80 and .PeersListenPort == 6881' data/ts/settings.json
    node --check "$plugins/deny.js"
    node <<'JS'
    const js = require('node:fs').readFileSync('module/LampaWeb/plugins/deny.js', 'utf8');
    const assert = require('node:assert/strict');
    assert(js.includes('botUsername: "test_bot"') && !js.includes('{serviceName}'));
    const Lampa = { Storage: { get: () => "" }, Utils: { addUrlComponent: (url, param) => url + '?' + param } };
    const url = token => new Function('Lampa', js.replace('{token}', token) + '\nreturn urlFor("/");')(Lampa);
    assert.equal(url(""), '/');
    assert.equal(url('abc'), '/?token=abc');
    JS
    if sh start.sh touch unexpected; then exit 1; fi
    test ! -e unexpected

    mkdir scripts quartz
    ln --symbolic ${source quartz "/usr/src/app/quartz/quartz.config.yaml"} quartz/quartz.config.yaml
    substitute ${start quartz} quartz.sh \
      --replace-fail /run/quartz.tar.gz ${source quartz "/run/quartz.tar.gz"} \
      --replace-fail /usr/src/app/ "$PWD/"
    ln --symbolic ${pkgs.writeShellScript "npm" ''test "$1" = ci && test -f package-lock.json''} scripts/npm
    ln --symbolic ${pkgs.writeShellScript "build" "test -f quartz.config.yaml"} scripts/build-quartz.sh
    ln --symbolic ${pkgs.writeShellScript "watch" "printf watching"} scripts/watch-and-build-quartz.sh
    export PATH="$PWD/scripts:$PATH" AUTO_REBUILD=${quartz.environment.AUTO_REBUILD}
    test "$(sh quartz.sh true)" = watching
    jq --exit-status '.version | startswith("5.")' quartz/package.json
    test -x quartz/quartz/bootstrap-cli.mjs
    test -f quartz/quartz.config.default.yaml
    yq --exit-status '.extends == "default" and .configuration.baseUrl == "notes.${nas.config.networking.fqdn}"' quartz/quartz.config.yaml
    mv quartz/quartz.config.yaml missing
    if sh quartz.sh touch unexpected; then exit 1; fi
    test ! -e quartz/unexpected
    touch "$out"
  ''

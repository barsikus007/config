# [cheatsheet](./README.md)

## nixpkgs

- [index](https://github.com/NixOS/nixpkgs/blob/master/pkgs/top-level/all-packages.nix)
  - `code $(nix eval --file '<nixpkgs>' path)/pkgs/top-level/all-packages.nix`
- [phases order](https://nixos.org/manual/nixpkgs/unstable/#sec-stdenv-phases)
- [builder status nixos-unstable](https://hydra.nixos.org/jobset/nixos/trunk-combined/latest-eval)
- [attributes ordering](https://github.com/jtojnar/nixpkgs-hammering/blob/main/explanations/attribute-ordering.md)

### speedtest

feat: gemini

```shell
# 1. Вычисляем хэш текущего ядра Linux из пути в /nix/store
HASH=$(readlink --canonicalize /run/current-system/kernel | grep --only-matching --perl-regexp '/nix/store/\K[a-z0-9]{32}')

# 2. Получаем прямой URL к .nar архиву из кэша
NAR_URL=$(curl --silent https://cache.nixos.org/$HASH.narinfo | grep --only-matching --perl-regexp 'URL: \K.*')

# 3. Если файл найден в кэше - качаем и замеряем скорость
if [ -z "$NAR_URL" ]; then
  echo "Ваше ядро собрано локально или отсутствует в кэше. Попробуйте другой пакет."
else
  echo "Тестируем на файле: $NAR_URL"
  curl --location --output /dev/null --write-out "Speed: %{speed_download} B/s\n" "https://cache.nixos.org/$NAR_URL"
fi
```

### misc

- ventoy: `NIXPKGS_ALLOW_UNFREE=1 NIXPKGS_ALLOW_INSECURE=1 nix shell --impure nixpkgs#ventoy-full`
  - `sudo ventoy-web`
  - `mkdir tmp && sudo mount /dev/sdX1 tmp && sudo ventoy-plugson /dev/sdX`
    - `sudo umount tmp; rm --dir tmp/`
  - `sudo -E qemu-system-x86_64 -enable-kvm -m 4G -vga std -drive if=pflash,format=raw,readonly=on,file=/run/libvirt/nix-ovmf/edk2-x86_64-code.fd -drive file=/dev/sdX,format=raw,snapshot=on`
    - remove `-drive if=pflash,...` for legacy BIOS

## nixos

### nixos-rebuild

```shell
# no internet
nh os switch /home/ogurez/config/nix -- --option substitute false
```

### ISO with initial soft

```shell
nix build ./nix#nixos-minimalIso
cp ./result/iso/*.iso  /run/media/$USER/Ventoy/ventoy/ISO/Linux/ && sync
dd bs=4M conv=fsync oflag=direct status=progress if=./result/iso/nixos-minimal- of=/dev/sd
qemu-system-x86_64 -enable-kvm -m 256 -cdrom result/iso/nixos-minimal*.iso -nic user,hostfwd=tcp::22222-:2222
qemu-system-x86_64 -enable-kvm -m 2048 -smp 4 -cdrom result/iso/nixos-graphical*.iso -nic user,hostfwd=tcp::22222-:2222
ssh root@localhost -p 22222 -o StrictHostKeyChecking=no -o ConnectionAttempts=60
# or just
nh os build-vm --hostname minimalIso-x86_64-linux
nh os build-vm --hostname minimalIso-x86_64-linux && ./result/bin/run-nixos-vm -monitor stdio
```

### config introspector

(use `nixos-rebuild repl`)

- show enabled programs/services
- show programs/services which can be enabled (based on packages in PATH)
- show unfree (paid) apps

```nix
#! nixos-rebuild repl
introspected = (import ./nix/lib/utils/config-introspector.nix { inherit pkgs config options; })
introspected.<tab>
```

### recover NixOS-on-ZFS system with liveUSB

```shell
sudo --login

zpool import -fR /mnt zroot
zfs load-key -a
zfs mount -a

mount /dev/disk/by-partlabel/disk-nvme-ESP /mnt/boot

nixos-enter
```

#### inside mounted system

```shell
mkdir -p /run/binfmt

mkdir -p /run/systemd/resolve
( set -o noclobber; printf 'nameserver 1.1.1.1\n' > /run/systemd/resolve/stub-resolv.conf )

NIX_REMOTE=local NIX_CONFIG='access-tokens =' \
  nixos-rebuild boot --flake /persistent/home/ogurez/config/nix#ROG14 \
  --log-format internal-json -v 2>&1 | rom


su - ogurez
```

#### after

```shell
zpool export zroot
```

## nix

### hash

```shell
nix hash file <filename>
nix-hash --type sha256 --sri --flat <filename>

nix hash path <filename>
nix-hash --type sha256 --sri <filename>

nix hash convert sha256:<full-sha256>
```

### don't stop build on hash mismatch (to mass-replace hashes)

```nix
let
  url = "";
  pkgs = import <nixpkgs> { };
in
(pkgs.fetchzip {
  inherit url;
  hash = "sha256-original+hash===============================" + "=";
  #? empty file (fetchurl)
  # hash = "sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=";
  #? empty path (fetchzip)
  # hash = "sha256-NOALhZKmrUZYUaRqZ0ZOB2EC/VEGymyzOi8VAJ0w1ZA=";

  nativeBuildInputs = [ pkgs.dpkg ];

  postFetch = ''
    echo
    echo "Calculating hash for $url"
    #? empty file (fetchurl)
    # ${pkgs.nix}/bin/nix --extra-experimental-features nix-command hash file "$out"
    #? empty path (fetchzip)
    ${pkgs.nix}/bin/nix --extra-experimental-features nix-command hash path "$out"
    echo sleep 9999
    echo
    sleep 9999
    # mv $out "$TMPDIR/unpack"
    # touch $out
  '';
}).outPath
```

let ... in approach

```nix
let
  fakefetchzip =
    _:
    fetchurl {
      inherit (_) url;
      # hash = "sha256-original+hash===============================" + "=";
      #? empty file (fetchurl)
      hash = "sha256-47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=";
      #? empty path (fetchzip)
      # hash = "sha256-NOALhZKmrUZYUaRqZ0ZOB2EC/VEGymyzOi8VAJ0w1ZA=";

      nativeBuildInputs = [ dpkg ];

      postFetch = ''
        echo
        echo "Calculating hash for $url"
        #? empty file (fetchurl)
        ${nix}/bin/nix --extra-experimental-features nix-command hash file "$out"
        #? empty path (fetchzip)
        # ${nix}/bin/nix --extra-experimental-features nix-command hash path "$out"
        echo sleep 9999
        echo
        sleep 9999
        # mv $out "$TMPDIR/unpack"
        # touch $out
      '';
    };
in fakefetchzip { url = "smth"; hash = "sha256-smth"; }
```

### advanced nix-copy-closure

you can copy whole system closure to offline machine this way

```shell
PACKAGE_NAME=bat
nix-store --export $(nix-store --query --requisites $(realpath $(which $PACKAGE_NAME))) | zstd | pv > $PACKAGE_NAME.closure.zst

zstdcat $PACKAGE_NAME.closure.zst | nix-store --import
zstdcat $PACKAGE_NAME.closure.zst | sudo nix-store --import --no-require-sigs

zstdcat $PACKAGE_NAME.closure.zst | ssh NAS "nix-store --import"
 REMOTE_PASSWORD=toor
#? /nix/var/nix/profiles/default/bin/nix-store
(echo $REMOTE_PASSWORD; zstdcat $PACKAGE_NAME.closure.zst) | ssh NAS "sudo -S nix-store --import --no-require-sigs"
```

### check closure size (can be used to check nixos module overhead)

```shell
nix path-info --closure-size --human-readable ./result
```

### bincache info

```shell
#? count derivations per cache
nix path-info --all --json --json-format 1 | jq --raw-output '.[] | if (.signatures | length) > 0 then .signatures[] | split(":")[0] else "local" end' | sort | uniq --count | sort --reverse --numeric-sort
#? list all derivations which were provided by CACHE_NAME
CACHE_NAME=nix-community.cachix.org
nix path-info --all --json --json-format 1 | jq --raw-output --arg cache_name "$CACHE_NAME" 'to_entries[] | select(.value.signatures // [] | any(contains($cache_name))) | .key [44:]' | sort | uniq --count
```

### override recipes

- [rust](https://nea.moe/blog/patching-nix-packages/)

### daemon build cgroup limit

```shell
#? set
sudo systemctl set-property --runtime nix-daemon.service CPUQuota=800% CPUWeight=10 IOWeight=10 MemoryHigh=12G
#? reset
sudo systemctl set-property --runtime nix-daemon.service CPUQuota= CPUWeight= IOWeight= MemoryHigh=
```

## python development

### [flake devShell](flake.nix)

```shell
nix develop ~/config/nix#python
# or
nix develop github:barsikus007/config?dir=nix#python
```

#### activate with [direnv](https://direnv.net/) `.envrc`

[vscode ext](https://marketplace.visualstudio.com/items?itemName=mkhl.direnv)

```shell
echo "use flake" > .envrc && direnv allow
```

#### x2nix

##### ? nix run github:nix-community/pip2nix -- generate --requirements requirements.txt

##### [pyproject2nix](https://wiki.nixos.org/wiki/Python#With_pyproject.toml)

###### [uv2nix](https://pyproject-nix.github.io/uv2nix/usage/hello-world.html)

uv2nix lets you fairly easily:

- use the UV package manager normally inside an impure shell
- use/set up an environment for projects using UV, which is quickly becoming the default python package manager
- build your package using nix

it's not perfect, you still need to make some edits to the uv2nix flake (e.g. when you want to change python version)

##### [dream2nix](https://dream2nix.dev/guides/pip/)

###### <https://github.com/DavHau/mach-nix>

<https://discourse.nixos.org/t/why-is-it-so-hard-to-use-a-python-package/19200/5>

unlike poetry2nix & co, it uses a full database to map out pip packages, and is pretty good in just making things work without packaging them IME

### [devenv](https://devenv.sh/getting-started/)

flake.nix with simplified nix syntax

```nix
{ pkgs, ... }:

{
  languages.python = {
    enable = true;
    uv = {
      enable = true;
      sync.enable = true;
    };
  };
}
```

#### [devbox](https://www.jetify.com/devbox/)

devenv analog with config in json

### other

#### [devshell (WIP)](https://numtide.github.io/devshell/getting_started.html)

#### [dev containers](https://containers.dev/)

- <https://dev.to/cmiles74/really-using-visual-studio-development-containers-561e>
- <https://habr.com/ru/companies/ruvds/articles/717110/>

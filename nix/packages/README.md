# [best Nix/OS packages ever](../README.md)

## testbed example for non NixOS

user passwd is `0`

```shell
nix --extra-experimental-features "nix-command flakes" run --impure 'github:nix-community/nixGL' -- nix --extra-experimental-features "nix-command flakes" run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix'
```

- to share a host directory as `/tmp/shared/`, set `SHARED_DIR` to an absolute path
  - `SHARED_DIR=~/Public/ nix run ./nix#testbed`
- on WSL Ubuntu disable pipewire QEMU section and launch with pulseaudio
  - `-audiodev pa,id=snd0,server=/mnt/wslg/PulseServer -device intel-hda -device hda-output,audiodev=snd0`

## openwrt

- `nix build ./nix#openwrt- <tab>`
  - if hash mismatch
    - `nix run <locally cloned nix-openwrt-imagebuilder>#generate-hashes <openwrt version>`
    - `nix build --override-input openwrt-imagebuilder <locally cloned nix-openwrt-imagebuilder> ./nix#openwrt`
- [luci web](http://0:60080)
- Ctrl+A -> x to quit from qemu

### repl

```nix
pkgs.lib.evalModules { modules = [ "${flake.inputs.dewclaw}/openwrt" (import ./nix/packages/openwrt/dewclaw) ]; specialArgs = { inherit pkgs; }; }
```

### deploy and vm test

```shell
nix run ./nix#openwrt-vm
nix run ./nix#openwrt-vm -- --reset
nix shell ./nix#dewclaw-env --command deploy-vm --reload
```

## [index](https://github.com/barsikus007/config/blob/0fd574bce9a5778219e436d9665c692c2c30a2c8/nix/flake.nix#L453)

- [gcc locales patched for easy ISO format](./locales-iso.nix)

### categorized

- fonts
  - [minecraftia 2](./auto/fonts/minecraftia.nix)
- games
  - [hytale launcher](./auto/games/hytale.nix)
    - rarely maintained
- gui
  - [bcompare diff tool](./auto/gui/bcompare.nix)
    - updated & wayland fix
    - `sed --in-place '/CheckID/d' ~/.config/bcompare5/BCState.xml.bak`
  - [davinci-resolve-communism](./auto/gui/davinci-resolve-studio.nix)
  - [fsearch](./auto/gui/fsearch.nix)
    - 0.3 update with index
  - [pkg-sender](./auto/gui/pkg-sender/package.nix)
  - [shikiwatch](./auto/gui/shikiwatch/package.nix)
    - example of unusual appimage packaging
  - [taskexplorer](./auto/gui/taskexplorer.nix)
    - Process Hacker / System Informer alternative for Linux
- hax
  - [hack-captive-portals](./auto/hax/hack-captive-portals.nix)
- libs
  - [mprint label printer driver](./auto/libs/mprint.nix)
  - goodix fprint scanner drivers for ROG14
- soft
  - [adbfs with libfuse experimental](./auto/soft/adbfs-rootless-libfuse-3.nix)
  - [free-turn-proxy](./auto/soft/free-turn-proxy.nix)

### [opencore EFI for ROG14](./opencore)

### [kompas3d](./kompas3d)

```shell
# educational / study version (default, kompas3d-fhs alias available)
nix run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix#kompas3d-study-fhs'
# home edition
nix run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix#kompas3d-home-fhs'
# free viewer version
nix run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix#kompas3d-viewer-fhs'
# on non NixOS
nix --extra-experimental-features "nix-command flakes" run --impure --override-input nixpkgs nixpkgs 'github:nix-community/nixGL' -- env NIXPKGS_ALLOW_UNFREE=1 nix run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix#kompas3d-study-fhs'
```

#### cleanup after store paths update

```shell
rm ~/.config/ascon/KOMPAS-3D/25/{recent_files.xml,KOMPAS.kit.config}
rm ~/.config/ascon/KOMPAS-3D\ Viewer/25/{recent_files.xml,KOMPAS.kit.config}
```

#### grdcontrol license service forwarding (commercial edition only)

```shell
# launch on computer with enough system parts (remote) lol
sudo NIXPKGS_ALLOW_UNFREE=1 nix --extra-experimental-features "nix-command flakes" run --impure --override-input nixpkgs nixpkgs 'github:barsikus007/config?dir=nix#grdcontrol'
# launch on computer with kompas (client)
socat TCP-LISTEN:3189,bind=127.0.0.1,fork TCP:<remote_ip>:3189
```

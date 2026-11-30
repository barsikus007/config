{ pkgs }:
with pkgs;
import ./11_powertoys.nix { inherit pkgs; }
++ import ./12_python.nix { inherit pkgs; }
++ import ./13_offline_toolkit.nix { inherit pkgs; }
++ [
  #! other (specific cli tools)
  (_7zip-zstd.override {
    enableUnfree = true;
  })
  gh
  gcc
  git-lfs
  isd
  cloc
  file
  prek # ? pre-commit alternative
  tlrc
  aria2
  sbctl # ? for systemd-boot (and lumine) secure boot
  unrar
  yq-go
  oxfmt
  oxlint
  nodejs
  # TODO: unstable: https://github.com/NixOS/nixpkgs/issues/594855
  # hadolint # ? Dockerfile
  pciutils # ? lspci
  usbutils # ? lsusb
  qrencode
  shellcheck
  ffmpeg-full
  #? files monitoring
  strace
  inotify-tools
  #? db tools
  lazysql
  pgcli
  litecli

  #! GUI
  f3d
  scrcpy
  bluetui
  flakePackages.fsearch # ? https://www.reddit.com/r/software/comments/t5n3cm/everything_for_linux/
  neovide
  audacity
  obsidian
  qdirstat
  xclicker
  handbrake
  antimicrox
  parsec-bin
  photocraft
  losslesscut
  qbittorrent
  flakePackages.taskexplorer
  linux-wifi-hotspot
  #? db tools
  sqlitebrowser
]

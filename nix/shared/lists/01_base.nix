{ pkgs }:
#? essential interactive tools
with pkgs;
[
  git

  bat
  duf
  gdu
  fzf
  (btop.override {
    cudaSupport = pkgs.stdenv.hostPlatform.isx86_64;
    rocmSupport = pkgs.stdenv.hostPlatform.isx86_64;
  })
  neovim
  zoxide

  ncurses # tput for convenient colors in scripts # * ubuntu:ncurses-bin # * termux:ncurses-utils
  # net-tools # arp
]

{ pkgs, specialArgs }:
#? interactive home-manager env runnable on any host without activation:
#? home-files are symlinked into a tmp HOME, so nothing lands in the real one
let
  hm = specialArgs.inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    #? out-of-store symlinks (starship.toml, shell/, nvim init.lua) must resolve on the remote host
    extraSpecialArgs = specialArgs // {
      flakePath = "${../.}";
    };
    modules = [
      ../home
      ../home/shell/minimal.nix
      ../home/shell/neovim.nix
      { home.homeDirectory = "/tmp/nix-toolkit"; }
    ];
  };
  inherit (hm) config;
  #? system-level lists stay a separate env like on hosts, merging them into home-path collides (nvim, yazi)
  system-path = pkgs.buildEnv {
    name = "nix-toolkit-system-path";
    pathsToLink = [ "/bin" ];
    paths =
      import ../shared/lists/01_base.nix { inherit pkgs; }
      ++ import ../shared/lists/02_add.nix { inherit pkgs; }
      ++ (with pkgs; [
        #? server diagnostics
        dig
        lnav
        iperf3
        strace
        tcpdump
        lazyjournal
      ]);
  };
in
pkgs.writeShellScriptBin "nix-toolkit" ''
  set -o errexit -o nounset -o pipefail

  # ponytail: one shared HOME per host, per-user HOME needs homeDirectory resolved at runtime
  home=${config.home.homeDirectory}
  if [ -e "$home" ] && [ ! -O "$home" ]; then
    echo "$home belongs to another user (zsh compinit would refuse it), remove it first" >&2
    exit 1
  fi
  mkdir --parents "$home"
  cp --recursive --symbolic-link --force --no-preserve=mode --no-target-directory ${config.home-files} "$home"
  ln --symbolic --force --no-target-directory ${config.home.path} "$home/.nix-profile"
  #? same order as on hosts: user profile, then system (the remote one first, lists as fallback)
  #? SHELL: zellij panes and other spawned shells
  export HOME="$home" PATH="$home/.nix-profile/bin:$PATH:${system-path}/bin" SHELL=${config.programs.zsh.package}/bin/zsh
  [ $# -gt 0 ] || set -- "$SHELL"
  exec "$@"
''

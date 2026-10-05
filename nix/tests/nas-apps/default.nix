{ pkgs, self }:
let
  inherit (pkgs) lib;
  host = {
    imports = [
      ../../modules/nas/options.nix
      ../../modules/nas/network.nix
      ../../modules/nas/edge.nix
      ../../modules/nas/apps
    ];
    _module.args.username = "admin";
    #? same identity the compose stack used (PUID=1000 / PGID=100)
    users.users.admin = {
      isNormalUser = true;
      uid = 1000;
      group = "users";
    };
    networking.fqdn = "nas.local";
    #? extraInputRules is nftables-only, and the NAS runs nftables
    networking.nftables.enable = true;
  };
  #? the NAS runs nftables, and docker loads br_netfilter, so bridged traffic meets the forward hook
  bridged = {
    imports = [ host ];
    boot.kernelModules = [ "br_netfilter" ];
    boot.kernel.sysctl."net.bridge.bridge-nf-call-iptables" = 1;
  };
  eval =
    module:
    pkgs.nixos {
      imports = [
        host
        module
      ];
      system.name = "NAS";
      system.stateVersion = "26.11";
    };
  #? the bare test system fails the stock bootloader/uid assertions, only the registry's are of interest
  failures =
    cfg:
    map (a: a.message) (
      lib.filter (a: !a.assertion && lib.hasPrefix "nas.apps" a.message) cfg.assertions
    );
  check =
    name: checks:
    let
      bad = lib.attrNames (lib.filterAttrs (_: ok: !ok) checks);
    in
    pkgs.runCommand name { } (
      if bad == [ ] then "touch $out" else throw "${name}: ${lib.concatStringsSep "; " bad}"
    );
  #? every *.nix next to this file becomes the check `nas-apps-<name>`
  files = lib.filterAttrs (n: t: t == "regular" && lib.hasSuffix ".nix" n && n != "default.nix") (
    builtins.readDir ./.
  );
  args = {
    inherit
      pkgs
      self
      lib
      eval
      bridged
      failures
      ;
    cfg = self.nixosConfigurations.NAS.config;
  };
in
{
  nas-hardening = import ../nas-hardening.nix { inherit pkgs host; };
  nas-network = import ../nas-network.nix { inherit pkgs bridged; };
}
// lib.mapAttrs' (
  n: _:
  let
    name = "nas-apps-${lib.removeSuffix ".nix" n}";
  in
  lib.nameValuePair name (lib.callPackageWith (args // { check = check name; }) (./. + "/${n}") { })
) files

{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.nas;
  enabled = lib.filterAttrs (_: a: a.enable) cfg.apps;
  apps = lib.mapAttrs (
    name: a:
    let
      podman = a.container != null;
      nspawn = a.nspawn != null;
    in
    {
      inherit (a) zone address user;
      image = a.container.image or null;
      runtime =
        if nspawn then
          "nspawn"
        else if podman then
          "podman"
        else
          "native";
      url = if a.route == null || !cfg.edge.enable then null else cfg.edge.routes.${name}.url;
      #? an unescaped dash would put browser-node under nas-browser.slice
      slice = "nas-${utils.escapeSystemdPath name}.slice";
      units =
        if nspawn then
          [ "container@${name}" ]
        else
          (if podman then [ "podman-${name}" ] else a.units)
          ++ lib.optional (a.zone != "host") "netns-${name}"
          ++ lib.optional (lib.elem "rw" (lib.attrValues a.storage)) "nas-storage-${name}";
    }
  ) enabled;
  podmanApps = lib.filterAttrs (_: app: app.runtime == "podman") apps;
in
{
  config = lib.mkIf (apps != { }) {
    systemd.services = lib.mkMerge (
      lib.mapAttrsToList (
        _: app:
        lib.genAttrs app.units (_: {
          #? nixos-containers and immich set their own Slice
          serviceConfig.Slice = lib.mkForce app.slice;
        })
      ) apps
    );

    virtualisation.oci-containers.containers = lib.mapAttrs (_: app: {
      extraOptions = [ "--cgroup-parent=${app.slice}" ];
    }) podmanApps;

    environment.etc."nas/apps.json".text = builtins.toJSON apps;
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "nas";
        runtimeInputs = [
          pkgs.fzf
          pkgs.jq
          pkgs.util-linux
          config.systemd.package
        ]
        ++ lib.optional (podmanApps != { }) config.virtualisation.podman.package;
        text = builtins.readFile ./nas.sh;
      })
    ];
  };
}

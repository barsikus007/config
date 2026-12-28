{
  lib,
  pkgs,
  username,
  ...
}:
{
  imports = [ ./sunshined-vfio.nix ];

  home-manager.users.${username}.xdg.configFile."niri/config.kdl".source = lib.mkForce (
    pkgs.runCommand "niri-config-vfio.kdl" { } ''
      ${lib.getExe pkgs.gnused} \
        --expression 's|render-drm-device .*|render-drm-device "/dev/dri/renderD128"|' \
        --expression '/ignore-drm-device/d' \
        ${../../.config/niri/config.kdl} > $out
    ''
  );
}

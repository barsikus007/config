{
  lib,
  pkgs,
  config,
  username,
  ...
}:
{
  imports = [
    ./wayland.nix
    ./fonts.nix

    ./style/account.nix
  ];

  environment.systemPackages = with pkgs; [ glib.bin ];

  #? https://wiki.archlinux.org/title/Java#Java_applications_cannot_open_external_links
  # also for gio mount
  services.gvfs.enable = true;

  # TODO: unstable: https://github.com/nix-community/home-manager/issues/10203
  systemd.services."home-manager-${username}" =
    lib.mkIf (config.services.gvfs.enable && (config.home-manager.users or { }) ? ${username})
      {
        environment = {
          GIO_USE_VFS = "local";
          GVFS_DISABLE_FUSE = "1";
        };
      };
}

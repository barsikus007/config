{
  lib,
  pkgs,
  config,
  inputs,
  username,
  ...
}:
#? https://wiki.nixos.org/wiki/Niri
{
  #? https://github.com/epireyn/niri-flake/blob/2c9acaa7ebd5458f73e4977fff18cb3ea33d0471/flake.nix#L485
  nix.settings.extra-substituters = [ "https://niri-epireyn.cachix.org?priority=67" ];
  nix.settings.extra-trusted-public-keys = [
    "niri-epireyn.cachix.org-1:tlVyFN7CtsDT+ZcLPS+ekFWeT1X6X4OqvWqbBMyIzFA="
  ];
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        niri-flake = inputs.niri.packages.${prev.stdenv.hostPlatform.system};
      in
      {
        niri = niri-flake.niri-unstable;
        xwayland-satellite = niri-flake.xwayland-satellite-unstable;
      }
    )
  ];

  imports = [ ../. ];
  home-manager.users.${username}.imports = [ ../../../home/desktop/manager/niri.nix ];

  services.displayManager.defaultSession = "niri";
  services.greetd.settings.initial_session =
    lib.mkIf
      (
        config.services.displayManager.autoLogin.enable
        && config.services.displayManager.autoLogin.user != null
      )
      {
        command = "niri-session";
        user = config.services.displayManager.autoLogin.user;
      };

  programs.niri.enable = true;

  #? because it is set by the module with no configuration, overriding the common settings
  xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkIf (
    config.xdg.portal.config.common ? "org.freedesktop.impl.portal.FileChooser"
  ) (lib.mkForce config.xdg.portal.config.common."org.freedesktop.impl.portal.FileChooser");
  xdg.portal.config.niri."org.freedesktop.impl.portal.Secret" = lib.mkIf (
    config.xdg.portal.config.common ? "org.freedesktop.impl.portal.Secret"
  ) (lib.mkForce config.xdg.portal.config.common."org.freedesktop.impl.portal.Secret");

  environment.sessionVariables = {
    #? fix messed fonts in java GUI apps
    #? for <=jdk8 _JAVA_OPTIONS
    _JAVA_OPTIONS = "-Dawt.useSystemAAFontSettings=on -Dswing.aatext=true";
    JDK_JAVA_OPTIONS = "-Dawt.useSystemAAFontSettings=on -Dswing.aatext=true";
  };

  environment.systemPackages = with pkgs; [
    xwayland-satellite
    #? xwininfo -root -tree | grep --invert-match '(has no name): ()'
    xwininfo
  ];
}

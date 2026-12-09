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

  #? auto-themed Qt apps (KeePassXC) read the portal color-scheme once at startup and
  #? silently fall back to light if it is not up yet; systemd-xdg-autostart-generator orders
  #? them only `After=graphical-session.target`, same as the portal, so a per-unit drop-in
  #? orders each one after the portal; list comes from home-manager `xdg.autostart.entries`,
  #? so new entries get the drop-in for free;
  #? no env import needed: the portal unit is `Requisite=graphical-session.target`, and
  #? niri exports DISPLAY/WAYLAND_DISPLAY before reaching it
  #? uses `systemd.user.units` with raw text, not `systemd.user.services`: the latter
  #? auto-injects `[Service]` (PATH, Environment, ...) which under `asDropin` would
  #? override the real unit env; pattern matches `nixos/.../systemd/oomd.nix`
  systemd.user.units = lib.listToAttrs (
    map (
      entry:
      let
        #? strip store-path context from `baseNameOf` so it can be used as
        #? an attribute name (Nix rejects "string refers to a store path")
        desktop = builtins.unsafeDiscardStringContext (baseNameOf entry);
        #? generator naming: `app-<basename-without-.desktop>@autostart.service`, `-` escaped as `\x2d`
        instance = "app-${lib.replaceStrings [ "-" ] [ "\\x2d" ] (lib.removeSuffix ".desktop" desktop)}@autostart.service";
      in
      {
        name = instance;
        value = {
          overrideStrategy = "asDropin";
          text = /* ini */ ''
            [Unit]
            After=xdg-desktop-portal.service
            Wants=xdg-desktop-portal.service
          '';
        };
      }
    ) config.home-manager.users.${username}.xdg.autostart.entries
  );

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

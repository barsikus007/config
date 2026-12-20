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
        niri = niri-flake.niri-unstable.override {
          patches = [
            #? https://github.com/niri-wm/niri/pull/3246, use the newer feat/cursor-zoom-v4 branch
            (prev.fetchpatch2 {
              name = "niri-zoom-v4.patch";
              url = "https://github.com/Atan-D-RP4/niri/compare/87b894424e1e190517690de099542679a0eddb97...262503ae5586f8a8df44ccd199e24ada95ea233f.diff";
              hash = "sha256-Zl7a6j8a3GwNg/+ksp2C4nfS3J+EttksqxCP/ndHyzs=";
            })
            #? https://github.com/niri-wm/niri/pull/3800
            (prev.fetchpatch2 {
              name = "niri-virtual-outputs.patch";
              url = "https://github.com/niri-wm/niri/commit/2ac457c019fad066bf92377e024a3deb0db15ae6.diff";
              # zoom-v4 needs the output viewport for scanout visibility
              decode = "sed 's/render_to_vec(ctx, output, true)/render_to_vec(ctx, output, true, self.output_view(output))/'";
              hash = "sha256-K2EZaiF7l7AHH7vgZsADZLQzU22bsCPGch56jJeQBFs=";
            })
            (prev.fetchpatch2 {
              name = "niri-screencopy-dmabuf.patch";
              url = "https://github.com/niri-wm/niri/commit/fe131547013e25f8b9223b8401f25608250a123c.diff";
              # drop context from xx_hotkey (not in this pin) and the render callback changed by zoom-v4
              decode = ''(sed '/^ use crate::protocols::xx_hotkey::/d; /^ .*elements\.push(elem);$/,+1d' | recountdiff)'';
              hash = "sha256-1XG7D2DTt3K3wQfUYbpVENQnPd1zGOgU6rSeMq8/Ilk=";
            })
          ];
        };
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

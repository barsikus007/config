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
        # keep only shared context around imports, recountdiff fixes hunk sizes and offsets
        adaptPatch = edits: "(sed ${lib.escapeShellArg edits} | recountdiff)";
      in
      {
        niri = niri-flake.niri-unstable.override {
          patches = [
            #? https://github.com/niri-wm/niri/pull/3246, use the newer feat/cursor-zoom-v4 branch
            (prev.fetchpatch2 {
              name = "niri-zoom-v4.patch";
              url = "https://github.com/Atan-D-RP4/niri/compare/87b894424e1e190517690de099542679a0eddb97...262503ae5586f8a8df44ccd199e24ada95ea233f.diff";
              # split imports around xx_hotkey and trim context changed by send_notification
              decode = adaptPatch ''
                /^ use self::pick_window_grab::/,+2d
                /^ use crate::ui::mru::{WindowMru, WindowMruUi};/i@@ -63 +63 @@
                /^ use crate::input::pick_color_grab::/,+1d
                /^     apply_libinput_settings, mods_with_finger_scroll_binds,/,+1d
                /^         let path = path\.take();/,+1d
                /^ .*self\.niri\.save_screenshot(size, pixels,/,+1d
              '';
              hash = "sha256-iyg+bBcwPM2su3Y7WTm5O/hk8xsnyc4q3DzJd6TVnss=";
            })
            #? https://github.com/niri-wm/niri/pull/3800
            (prev.fetchpatch2 {
              name = "niri-virtual-outputs.patch";
              url = "https://github.com/niri-wm/niri/commit/2ac457c019fad066bf92377e024a3deb0db15ae6.diff";
              # skip context before PresentationState where pointer_warp was added
              # zoom-v4 needs the output viewport for scanout visibility
              decode = adaptPatch ''
                /^ use smithay::wayland::output::OutputManagerState;/,+2d
                s/render_to_vec(ctx, output, true)/render_to_vec(ctx, output, true, self.output_view(output))/
              '';
              hash = "sha256-d/9F6ku0IG9ktzF6SlDFscvL2T9bCLUwE90Rpwq/T98=";
            })
            (prev.fetchpatch2 {
              name = "niri-screencopy-dmabuf.patch";
              url = "https://github.com/niri-wm/niri/commit/fe131547013e25f8b9223b8401f25608250a123c.diff";
              # split imports around WlPointer and trim context changed by xx_hotkey and zoom-v4
              decode = adaptPatch ''
                /^ use std::io::Write;/d
                /^ use smithay::desktop::{PopupKind, PopupManager};/d
                /^ use .*::wl_surface::WlSurface;/,+1c@@ -29 +29 @@
                /^ use smithay::wayland::compositor::/,+2d
                /^ use crate::protocols::output_management::/,+2d
                /^ .*elements\.push(elem);$/,+1d
              '';
              hash = "sha256-Gt3ywEWBt6wOdqSWVwOPQNIWdwdDzwA8hBjQetHiIJo=";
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

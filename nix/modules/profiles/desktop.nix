{ username, ... }:
{
  imports = [
    ../desktop/sound
    ../desktop/sound/popping-fix.nix
    ../desktop/sound/usb-events.nix

    ../gui/throne.nix
    ../gui/remote.nix

    # ../services/hyprwhspr.nix
    ../services/whisrs.nix
  ];
  home-manager.users.${username}.imports = [
    ../../home/xdg/desktop.nix

    ../../home/gui/keepassxc.nix
    # ../../home/gui/quickshare.nix
    ../../home/gui/neovide.nix
    ../../home/gui/mpv.nix
    ../../home/gui/vscode.nix
    ../../home/gui/browser
    ../../home/gui/browser/firefox-cheburnet.nix
    ../../home/gui/social
    ../../home/gui/office.nix
    ../../home/gui/bcompare.nix
  ];
}

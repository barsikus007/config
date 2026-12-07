{
  pkgs,
  config,
  username,
  ...
}:
let
  inherit (import ../../lib { inherit pkgs; }) replaceDesktopItem;
in
{
  home-manager.users.${username}.xdg.autostart.entries = [
    (replaceDesktopItem config.programs.throne.package "throne.desktop"
      "${config.programs.throne.package}/share/throne/Throne -tray -appdata"
    )
    # extraConfig = {
    #   "X-KDE-autostart-after" = "panel";
    # };
    # outName = "Throne.desktop";
  ];
  programs.throne = {
    #? https://github.com/throneproj/Throne/issues/625#issuecomment-3181124179
    #! Routing -> Routing settings -> DNS -> Direct DNS: `8.8.8.8`
    enable = true;
    tunMode.enable = true;
  };
}

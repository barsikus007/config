{
  lib,
  pkgs,
  config,
  ...
}:
let
  phoenix = lib.findFirst (
    package: (package.pname or null) == "discord-phoenix"
  ) null config.home.packages;
  replaceDesktopItem =
    package: name: newExec:
    (pkgs.runCommand name { } ''
      mkdir --parents $out
      src=${package}/share/applications/${name}
      sed 's|^Exec=.*$|Exec=${newExec}|' "$src" > $out/${name}
    '')
    + /${name};
in
{
  xdg.autostart = {
    enable = true;
    entries = [
      (replaceDesktopItem pkgs.throne "throne.desktop"
        "${pkgs.throne}/share/throne/Throne -tray -appdata"
      )
      # extraConfig = {
      #   "X-KDE-autostart-after" = "panel";
      # };
      # outName = "Throne.desktop";

      (replaceDesktopItem pkgs.ayugram-desktop "com.ayugram.desktop.desktop" "AyuGram -autostart")
      # (replaceDesktopItem config.programs.nixcord.finalPackage.discord "discord.desktop"
      #   "Discord --start-minimized"
      # )
      # (replaceDesktopItem config.programs.nixcord.finalPackage.vesktop "vesktop.desktop"
      #   "vesktop --start-minimized"
      # )

      #? Requires & After tray.target
      # (replaceDesktopItem pkgs.syncthingtray "syncthingtray.desktop"
      #   "syncthingtray qt-widgets-gui --single-instance --wait"
      # )
      # extraConfig = {
      #   "X-GNOME-Autostart-Delay" = 0;
      #   "X-GNOME-Autostart-enabled" = true;
      #   "X-LXQt-Need-Tray" = true;
      # };
    ]
    ++ lib.optional (phoenix != null) (
      replaceDesktopItem phoenix "discord-phoenix.desktop" "discord-phoenix --start-minimized"
    );
  };
}

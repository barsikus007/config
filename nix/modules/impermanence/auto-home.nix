{
  lib,
  config,
  ...
}:
{
  custom.persist = {
    home = {
      directories =
        lib.optional config.programs.firefox.enable ".config/mozilla/firefox"
        ++ lib.optional config.programs.chromium.enable ".config/chromium"
        ++ lib.optional config.programs.libreoffice.enable ".config/libreoffice"
        ++ lib.optional config.services.easyeffects.enable ".config/easyeffects"
        ++ lib.optional config.services.ludusavi.enable ".config/ludusavi"
        ++ lib.optional config.programs.thunderbird.enable ".thunderbird"
        ++ lib.optional config.programs.element-desktop.enable ".config/Element"
        ++ lib.optional (config.programs.nixcord.discord.electron.enable or false) ".config/discord"
        ++ lib.optional (config.programs.nixcord.vesktop.enable or false) ".config/vesktop";

      files = lib.optional config.services.syncthing.tray.enable {
        file = ".config/syncthingtray.ini";
        method = "symlink";
      };
    };

    shit.home.directories =
      lib.optional config.programs.noctalia.enable ".cache/noctalia" # ? to disable prompt on startup
      ++ lib.optional config.programs.vicinae.enable ".cache/vicinae";
  };
}

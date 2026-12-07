{
  dock = [
    "org.kde.dolphin"
    "org.wezfurlong.wezterm"

    "firefox"

    "code"
    "com.ayugram.desktop"

    # "discord"
    "discord-phoenix"
    # "vesktop"
    # "dorion"

    "md.obsidian.Obsidian"
    "bcompare"
  ];
  shortcuts = [
    #? name is alphanumeric, space and -
    {
      name = "Open Launcher";
      command = "vicinae toggle";
      keys = "Mod+S";
    }
    {
      name = "Open PID of Focused Window in btop";
      command = "inspect-window";
      keys = "Mod+Ctrl+Grave"; # ? `
    }

    #? powertoys
    {
      name = "Capture Screen Region then Extract Text with OCR";
      command = "ocr-screen-region";
      keys = "Mod+Shift+T";
    }
    {
      name = "Open Color Picker";
      command = "hyprpicker --autocopy --notify";
      keys = "Mod+Shift+C";
    }
  ];
}

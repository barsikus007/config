{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
#? non-specific KDE settings, used by KDE apps even without KDE itself
{
  imports = [
    inputs.plasma-manager.homeModules.plasma-manager
  ];

  programs.plasma = {
    enable = true;
    overrideConfig = true;

    configFile = {
      "kdeglobals"."General"."TerminalApplication" = "wezterm";
      "kdeglobals"."General"."TerminalService" = "org.wezfurlong.wezterm.desktop";
      "kdeglobals"."Shortcuts"."Redo" = "Ctrl+Y";
      # "kdeglobals"."PreviewSettings"."EnableRemoteFolderThumbnail" = true;
      "kdeglobals"."PreviewSettings"."MaximumRemoteSize" = 1073741824; # 1 GiB

      #? kde file portal settings
      # "dolphinrc"."KFileDialog Settings"."Places Icons Auto-resize" = false;
      # "dolphinrc"."KFileDialog Settings"."Places Icons Static Size" = 22;

      # "kdeglobals"."KFileDialog Settings"."Allow Expansion" = false;
      # "kdeglobals"."KFileDialog Settings"."Automatically select filename extension" = true;
      # "kdeglobals"."KFileDialog Settings"."Breadcrumb Navigation" = true;
      # "kdeglobals"."KFileDialog Settings"."Decoration position" = 2;
      # "kdeglobals"."KFileDialog Settings"."LocationCombo Completionmode" = 5;
      # "kdeglobals"."KFileDialog Settings"."PathCombo Completionmode" = 5;
      # "kdeglobals"."KFileDialog Settings"."Show Bookmarks" = false;
      # "kdeglobals"."KFileDialog Settings"."Show Full Path" = false;
      # "kdeglobals"."KFileDialog Settings"."Show Inline Previews" = true;
      # "kdeglobals"."KFileDialog Settings"."Show Preview" = false;
      # "kdeglobals"."KFileDialog Settings"."Show Speedbar" = true;
      "kdeglobals"."KFileDialog Settings"."Show hidden files" = true;
      #? to forbid ColorScheme to change by itself
      #? stylix pins its dark scheme in the system kdeglobals; KColorSchemeManager apps then ignore darkman
      "kdeglobals"."UiSettings"."ColorScheme" = "";
      # "kdeglobals"."KFileDialog Settings"."Sort by" = "Name";
      # "kdeglobals"."KFileDialog Settings"."Sort directories first" = true;
      # "kdeglobals"."KFileDialog Settings"."Sort hidden files last" = false;
      # "kdeglobals"."KFileDialog Settings"."Sort reversed" = false;
      # "kdeglobals"."KFileDialog Settings"."View Style" = "DetailTree";

      "dolphinrc"."General"."ShowFullPath" = true;
      "dolphinrc"."General"."BrowseThroughArchives" = true;
      "dolphinrc"."DetailsMode"."PreviewSize" = 16;

      # "kiorc"."Confirmations"."ConfirmDelete" = true;
      # "kiorc"."Executable scripts"."behaviourOnLaunch" = "execute";

      #? QFileDialog (used by xdg-desktop-portal-kde for directory=true) reads shortcuts from QtProject.conf
      #? it replaces with dolphin when kdePackages.plasma-integration is added
      "QtProject.conf"."FileDialog"."shortcuts" = lib.concatStringsSep ", " [
        "file:"
        "file://${config.home.homeDirectory}"
        "file:///persistent${config.home.homeDirectory}"
        "file://${config.home.homeDirectory}/Downloads"
        "file://${config.home.homeDirectory}/Sync"
        "file://${config.home.homeDirectory}/Projects"
        "file://${config.home.homeDirectory}/Games"
        "file://${config.home.homeDirectory}/Pictures"
        "file://${config.home.homeDirectory}/Videos"
        "file://${config.xdg.dataHome}/wine/drive_c/users/${config.home.username}/AppData"
        "file:///run/media/${config.home.username}/NAS"
      ];
    };
  };

  #? dolphin global view properties live in a xattr, not a config file, to check:
  #? getfattr --name=user.kde.fm.viewproperties#1 --only-values --encoding=text ~/.local/share/dolphin/view_properties/global
  home.activation.dolphinViewProperties =
    let
      setfattr = lib.getExe' pkgs.attr "setfattr";
      viewPropsDir = "$HOME/.local/share/dolphin/view_properties/global";
      viewPropsAttr = "user.kde.fm.viewproperties#1";
      dolphinViewPropertiesText = ''
        [Dolphin]
        Version=4
        ViewMode=1
        VisibleRoles=Details_text,Details_size,Details_modificationtime,Details_type,CustomizedDetails

        [Settings]
        HiddenFilesShown=true
      '';
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir --parents "${viewPropsDir}"
      run ${setfattr} --name='${viewPropsAttr}' --value=$'${dolphinViewPropertiesText}' "${viewPropsDir}"
    '';
}

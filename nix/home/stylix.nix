{
  config,
  lib,
  options,
  ...
}:
{
  imports = [ ./gui/browser/firefox-stylix.nix ];

  config = lib.mkMerge [
    {
      #? to apply cursors set by stylix
      home.pointerCursor.enable = true;

      stylix = {
        enable = true;
        # autoEnable = false;
        targets = {
          #? stylix uses kvantum for theming, hardcoding svg (which is used for element shapes)
          #? I don't like these shapes so I decided to just rollback to breeze
          #? and also, no support for kde platform
          qt.enable = false;
          #? stop creating ~/.themes and breaking breeze linking
          gtk.flatpakSupport.enable = false;

          #? conflicts with custom theme
          bat.enable = false;
          #? isn't switching with script
          fzf.enable = false;
          #? conflicts with current setup
          mpv.enable = false;
          #? conflicts with current setup
          starship.enable = false;
          #? conflicts with custom theme
          vscode.enable = false;
          #? theme is unreadable
          gdu.enable = false;
          #! theme could be unreadable, but now it is ok
          # nixcord.enable = false;
          #? looks fucked with fonts
          mangohud.fonts.enable = false;
          # TODO: unstable: https://github.com/nix-community/stylix/pull/2528
          nvf.enable = false;
          # TODO: unstable: https://github.com/nix-community/stylix/issues/2582
          river.enable = false;

          firefox.profileNames = [ "default" ];
          firefox.fonts.enable = false;
        };
      };

      #! this thing needs all extensions settings to be declared
      # stylix.targets.firefox.colorTheme.enable = true;
      # programs.firefox.profiles.default.extensions.force = true;

      programs.neovide.settings.font = {
        normal = [ config.stylix.fonts.monospace.name ];
        size = config.stylix.fonts.sizes.terminal;
      };
    }
    # TODO: unstable: https://github.com/nix-community/stylix/issues/2508
    (lib.optionalAttrs (options.programs ? nvf) {
      programs.nvf.settings.vim = lib.mkIf config.stylix.enable {
        theme = {
          enable = true;
          default = "base16";
          themes.base16.enable = true;
          themes.base16.setupOpts = {
            inherit (config.lib.stylix.colors.withHashtag)
              base00
              base01
              base02
              base03
              base04
              base05
              base06
              base07
              base08
              base09
              base0A
              base0B
              base0C
              base0D
              base0E
              base0F
              ;
          };
        };
        statusline.lualine.setupOpts.options.theme = "base16";
      };
    })
  ];
}

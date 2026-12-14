{
  lib,
  pkgs,
  config,
  inputs,
  username,
  ...
}:
#! 580Mb
{
  imports = [
    inputs.stylix.nixosModules.stylix

    ./stylix-darkman.nix
  ];
  home-manager.users.${username}.imports = [ ../home/stylix.nix ];

  stylix = {
    #? shared
    enable = true;
    # TODO: unstable: https://github.com/nix-community/stylix/blob/master/stylix/release.nix
    enableReleaseChecks = false;
    # autoEnable = false;
    #? https://github.com/tinted-theming/schemes/tree/spec-0.11/base16
    # base16Scheme = "${pkgs.base16-schemes}/share/themes/gruvbox-dark-hard.yaml";
    #! upstream shades-of-purple.yaml misuses bg slots (base01=acid-green, base02=yellow) -> unreadable
    # base16Scheme = "${pkgs.base16-schemes}/share/themes/shades-of-purple.yaml";
    #? restore real Shades of Purple dark backgrounds
    # override = {
    #   base01 = "2d2b55"; #! lighter background
    #   base02 = "454284"; #! selection background
    # };
    #? own base16 map from ahmadawais/shades-of-purple-vscode (super-dark); base00-07 = monotonic dark->light ramp
    base16Scheme = ./shades-of-purple-super-dark.yaml;
    image = pkgs.fetchurl {
      url = "https://w.wallhaven.cc/full/d6/wallhaven-d6288g.jpg";
      hash = "sha256-YBHKXQuDwrRXsbdgkF4kyrcvoCxMm5KDo23Hy86O+zs=";
    };
    cursor = {
      size = 24;
      package = pkgs.flakePackages.thinkable-cursors;
      name = "THINKABLE";
    };
    opacity = lib.mkIf config.custom.blur.enable {
      desktop = 0.75;
      popups = 0.75;
      terminal = 0.85;
    };
    polarity = "dark";

    fonts = {
      serif = {
        package = pkgs.noto-fonts;
        name = "Noto Serif";
      };
      sansSerif = {
        package = pkgs.noto-fonts;
        name = "Noto Sans";
      };
      monospace = {
        package = pkgs.cascadia-code;
        name = "Cascadia Code NF";
      };
      sizes = {
        applications = 10;
        terminal = 12;
      };
    };

    icons = {
      enable = true;
      light = "breeze";
      dark = "breeze-dark";
      package = pkgs.kdePackages.breeze-icons;
    };

    targets = {
      #? no support for kde platform
      qt.enable = false;
      #? I don't like how it looks
      plymouth.enable = false;
      #? it triggers gdm and gnome-shell rebuilds
      # gnome.enable = false;
      #? nixos-icons -> gschema.override -> gdm -> gnome-shell chain causes cache misses; also pulls 760M archive
      # nixos-icons.enable = false;
      #? bottles -> gtksourceview5 chain causes cache misses
      # gtksourceview.enable = false;
      #? I use kmscon btw
      console.enable = false;
    };
  };
}

{
  lib,
  pkgs,
  config,
  username,
  extendModules ? null,
  ...
}:
let
  cfg = config.stylix-activationless;

  commonModule = {
    stylix-activationless.enable = lib.mkForce false;
  };

  lightSys = extendModules {
    modules = [
      commonModule
      {
        stylix = {
          base16Scheme = lib.mkForce cfg.light.base16Scheme;
          image = lib.mkForce cfg.light.image;
          polarity = lib.mkForce cfg.light.polarity;
        };
        home-manager.users.${username} = {
          programs.bat.config.theme = lib.mkForce "Coldark-Cold";
        };
      }
    ];
  };

  darkSys = extendModules {
    modules = [
      commonModule
      {
        home-manager.users.${username} = {
          programs.bat.config.theme = "Coldark-Dark";
        };
      }
    ];
  };

  # user diff
  baseHome = darkSys.config.home-manager.users.${username}.home.file;
  lightHome = lightSys.config.home-manager.users.${username}.home.file;
  allHomeKeys = builtins.filter (k: baseHome ? ${k} && lightHome ? ${k}) (
    builtins.attrNames (baseHome // lightHome)
  );

  #? ignore paths dependent on any environment change
  isUserIgnored =
    target:
    lib.hasInfix "systemd/user" target
    || lib.hasInfix "mozilla/firefox" target
    || lib.hasInfix "fontconfig" target
    || lib.hasInfix "tmux" target
    || lib.hasInfix "zsh/" target
    || lib.hasInfix ".profile" target
    || lib.hasInfix "autostart" target
    || lib.hasInfix "environment.d" target;

  #? all themed paths
  darkXdg = darkSys.config.home-manager.users.${username}.xdg.configFile;
  lightXdg = lightSys.config.home-manager.users.${username}.xdg.configFile;
  hasGtk4Css = darkXdg ? "gtk-4.0/gtk.css" && lightXdg ? "gtk-4.0/gtk.css";
  gtk4Target = darkXdg."gtk-4.0/gtk.css".target;
  themeHomeKeys = builtins.filter (
    k:
    let
      b = baseHome.${k};
      l = lightHome.${k};
      target = b.target or k;
    in
    !isUserIgnored target
    && (!hasGtk4Css || target != gtk4Target)
    && (
      if (b ? text && l ? text && b.text != null && l.text != null) then
        b.text != l.text
      else
        (toString b.source) != (toString l.source)
    )
  ) allHomeKeys;
  getFileSource =
    entry: fallbackName:
    if entry ? source && entry.source != null then
      entry.source
    else
      pkgs.writeText fallbackName entry.text;
  getHomeSource =
    s: k:
    let
      entry = s.config.home-manager.users.${username}.home.file.${k};
    in
    getFileSource entry (baseNameOf (entry.target or k));
  #? gtk4 loads gtk-4.0/gtk.css once at startup and re-evaluates @media on color-scheme change
  gtk4MediaCss = pkgs.runCommandLocal "gtk4-media.css" { } ''
    {
      printf '@media (prefers-color-scheme: dark) {\n'
      cat ${getFileSource darkXdg."gtk-4.0/gtk.css" "gtk4-dark.css"}
      printf '}\n@media (prefers-color-scheme: light) {\n'
      cat ${getFileSource lightXdg."gtk-4.0/gtk.css" "gtk4-light.css"}
      printf '}\n'
    } > "$out"
  '';
  userDarkFarm = pkgs.linkFarm "stylix-user-dark" (
    map (k: {
      name = baseHome.${k}.target or k;
      path = getHomeSource darkSys k;
    }) themeHomeKeys
  );
  userLightFarm = pkgs.linkFarm "stylix-user-light" (
    map (k: {
      name = baseHome.${k}.target or k;
      path = getHomeSource lightSys k;
    }) themeHomeKeys
  );
  getPlasmaScript =
    s:
    let
      raw = s.config.home-manager.users.${username}.home.activation.configure-plasma.data or "";
      cleaned = lib.removeSuffix "\n" (lib.removePrefix "\n" raw);
      words = lib.splitString " " cleaned;
    in
    if builtins.length words >= 2 then
      builtins.appendContext (builtins.elemAt words 1) (builtins.getContext raw)
    else
      null;
in
{
  options.stylix-activationless = {
    enable = lib.mkEnableOption "activationless Stylix theme switching" // {
      default = true;
    };
    lightConfig = lib.mkOption {
      internal = true;
      type = lib.types.anything;
      default = lightSys.config;
      description = "evaluated light configuration";
    };
    light = {
      polarity = lib.mkOption {
        type = lib.types.str;
        default = "light";
      };
      base16Scheme = lib.mkOption {
        type = lib.types.anything;
        default = "${pkgs.base16-schemes}/share/themes/github.yaml";
      };
      image = lib.mkOption {
        type = lib.types.anything;
        default = pkgs.fetchurl {
          url = "https://w.wallhaven.cc/full/ex/wallhaven-ex27dw.png";
          hash = "sha256-PdslF3LmU6Vr1NN5qJRNLXZqch3q8lcj5Ar6vf5zU30=";
        };
      };
    };
    farms = {
      userDark = lib.mkOption {
        internal = true;
        type = lib.types.package;
        default = userDarkFarm;
      };
      userLight = lib.mkOption {
        internal = true;
        type = lib.types.package;
        default = userLightFarm;
      };
    };
    scripts = {
      darkPlasma = lib.mkOption {
        internal = true;
        type = lib.types.nullOr lib.types.path;
        default = getPlasmaScript darkSys;
      };
      lightPlasma = lib.mkOption {
        internal = true;
        type = lib.types.nullOr lib.types.path;
        default = getPlasmaScript lightSys;
      };
    };
  };

  config = lib.mkIf (config.stylix.enable && cfg.enable && extendModules != null) {
    home-manager.users.${username} = {
      imports = [
        ../home/stylix-darkman.nix
        { programs.bat.config.theme = "Coldark-Dark"; }
      ];

      home.file = lib.genAttrs themeHomeKeys (k: {
        source = lib.mkForce (
          config.home-manager.users.${username}.lib.file.mkOutOfStoreSymlink
            "/home/${username}/.local/state/stylix/current/${baseHome.${k}.target or k}"
        );
      });

      xdg.configFile."gtk-4.0/gtk.css" = lib.mkIf hasGtk4Css {
        source = lib.mkForce gtk4MediaCss;
      };
    };
  };
}

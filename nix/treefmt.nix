{ pkgs }:
let
  inherit (pkgs) lib;
  toml = (pkgs.formats.toml { }).generate;

  pedantixConfig = toml "pedantix.toml" {
    formatter = "nixfmt";
    args = {
      sort = true;
      first = [
        "width"
        "height"
      ];
      last = [
        "<defaulted>"
        "..."
      ];
    };
    attrs.sort = false;
    #? https://swarsel.github.io/pedantix/presets.html
    files = [
      {
        pattern = "**/flake.nix";
        overrides = [
          {
            path = "outputs";
            args.first = [ "self" ];
          }
        ];
      }
      {
        pattern = "**/packages/**";
        preset = "nixpkgs-package";
        attrs.sort = true;
        overrides = [
          {
            path = "**.replacements";
            attrs.first = [
              "oldDependency"
              "newDependency"
            ];
          }
        ]
        ++
          map
            (path: {
              path = "**.${path}";
              attrs.first = [
                "name"
                "url"
                "owner"
                "repo"
                "rev"
                "tag"
                "hash"
                "sha256"
                "fetchSubmodules"
              ];
              attrs.sort = true;
            })
            [
              "srcs"
              "pkgsList"
              "fetchDebs"
            ];
      }
      {
        pattern = "**/packages/*";
        attrs.sort = false;
      }
      {
        pattern = "**/packages/openwrt/**";
        attrs.sort = false;
        overrides = [
          {
            path = "**.*";
            args.sort = false;
            # attrs.sort = false;
          }
        ];
      }
      {
        pattern = "**/lib/**";
        args.sort = false;
      }
    ];
  };

  #? double keys are repeated on purpose: each one is greppable as a whole
  statixConfig = toml "statix.toml" { disabled = [ "repeated_keys" ]; };

  includes = [ "*.nix" ];
  excludes = [ "**/.direnv/*" ];
  #! the linters have to skip exactly what `nix fmt` skips - deadnix, statix and fd all take the
  #! same globs, only under different flag names
  excludeArgs =
    flag:
    lib.escapeShellArgs (
      lib.concatMap (glob: [
        flag
        glob
      ]) excludes
    );
  #! treefmt has no dry-run, `nix fmt` always writes - this only reports
  #! deadnix and pedantix are covered by `.check` too, since they rewrite and a diff shows up there;
  #! `statix check` is the part nothing else sees - statix fix repairs less than check finds
  nix-lint = pkgs.writeShellApplication {
    name = "nix-lint";
    runtimeInputs = with pkgs; [
      fd
      statix
      deadnix
      pedantix
      nixfmt
    ];
    text = ''
      target="''${1:-.}"
      status=0

      deadnix --fail ${excludeArgs "--exclude"} "$target" || status=1
      #! statix reads statix.toml from cwd only, so the path is baked in
      statix check --config ${statixConfig} ${excludeArgs "--ignore"} "$target" || status=1
      fd --extension nix . "$target" ${excludeArgs "--exclude"} \
        --exec-batch pedantix --check --config ${pedantixConfig} || status=1

      exit "$status"
    '';
  };
in
pkgs.treefmt.withConfig {
  runtimeInputs = with pkgs; [
    deadnix
    statix
    pedantix
    nixfmt
    shfmt
  ];
  settings = {
    on-unmatched = "info";
    inherit excludes;
    formatter = {
      #? https://github.com/astro/deadnix
      deadnix = {
        inherit includes;
        command = "deadnix";
        options = [ "--edit" ];
      };
      #? https://github.com/molybdenumsoftware/statix
      statix = {
        inherit includes;
        command = "statix";
        options = [
          "fix"
          "--config"
          statixConfig
        ];
        no-positional-arg-support = true;
      };
      #? https://github.com/Swarsel/pedantix
      pedantix = {
        inherit includes;
        command = "pedantix";
        options = [
          "--config"
          pedantixConfig
        ];
        priority = 1;
      };
      shfmt = {
        command = "shfmt";
        includes = [
          "*.sh"
          "*.bash"
          "*.zsh"
          ".envrc"
          "**/.zshrc"
          "**/.profile"
        ];
        excludes = [
          "linux/.config/shell/aliases.sh"
          "linux/.config/shell/script-aliases.sh"
          "linux/.config/shell/soft-envs.sh"
        ];
        options = [
          "--write"
          "--indent"
          "2"
          "--case-indent"
        ];
      };
    };
  };
}
// {
  inherit nix-lint;
}

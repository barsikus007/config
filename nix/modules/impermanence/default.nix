{
  lib,
  config,
  inputs,
  username,
  ...
}:
#? https://github.com/nix-community/impermanence
let
  cfg = config.custom.persist;
  #? userless hosts have no home-manager user
  hm =
    config.home-manager.users.${username}.custom.persist or {
      home = {
        directories = [ ];
        files = [ ];
      };
      shit.home = {
        directories = [ ];
        files = [ ];
      };
    };
  shitDir = if cfg.shit.dir != null then cfg.shit.dir else cfg.dir;
in
{
  imports = [
    inputs.impermanence.nixosModules.impermanence
    ./auto.nix
  ];

  home-manager.sharedModules = [
    ./auto-home.nix
  ];

  fileSystems = lib.mkMerge [
    { ${cfg.dir}.neededForBoot = true; }
    (lib.mkIf (cfg.shit.dir != null) {
      ${cfg.shit.dir}.neededForBoot = true;
    })
  ];

  environment.persistence = lib.mkMerge [
    {
      ${cfg.dir} = {
        hideMounts = true;

        directories = lib.unique (
          [
            # "/etc/ssh"
            # "/var/db" # ? ./sudo/lectured/$(id --user)

            "/var/lib/nixos" # ? https://nixos.org/manual/nixos/unstable/#sec-state-users
            "/var/lib/systemd" # ? https://nixos.org/manual/nixos/unstable/#sec-var-systemd
            {
              #? systemd stores StateDirectory here for DynamicUser services; 0700 prevents access through recycled UIDs
              directory = "/var/lib/private";
              mode = "0700";
            }

            "/var/log" # ? https://nixos.org/manual/nixos/unstable/#sec-var-journal
          ]
          ++ cfg.directories
        );
        files = lib.unique (
          [
            # ! sadly, there is no way to pass secrets to initrd
            "/etc/machine-id" # ? https://nixos.org/manual/nixos/unstable/#sec-machine-id
          ]
          ++ cfg.files
        );
        users.${username} = {
          directories = lib.unique (
            [
              ".config/zsh"
            ]
            ++ cfg.home.directories
            ++ hm.home.directories
          );
          files = lib.unique (cfg.home.files ++ hm.home.files);
        };
      };
    }
    {
      ${shitDir} = {
        hideMounts = true;

        directories = lib.unique cfg.shit.directories;
        files = lib.unique cfg.shit.files;
        users.${username} = {
          directories = lib.unique (
            [
              ".cache/nix" # ? URL -> store path / narHash mapping
            ]
            ++ cfg.shit.home.directories
            ++ hm.shit.home.directories
          );
          files = lib.unique (cfg.shit.home.files ++ hm.shit.home.files);
        };
      };
    }
  ];
}

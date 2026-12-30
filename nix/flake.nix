{
  description = "https://никспобеда.рф";

  nixConfig = {
    extra-substituters = [
      "https://nix-community.cachix.org?priority=42"
      "https://barsikus007.cachix.org?priority=42"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "barsikus007.cachix.org-1:wCCngMmWxOBFp70+PqH21I2fHZKOSketryjLMh4vNV0="
    ];
  };

  inputs = {
    # nixpkgs-previous.url = "nixpkgs/commit_hash";
    # nixpkgs-fix-for-<smth>.url = "github:NixOS/nixpkgs/pull/1489/head"; # ? or use https://github.com/gepbird/nixpkgs-patcher
    nixpkgs.url = "nixpkgs/nixos-unstable";
    #? more secure: https://determinate.systems/blog/nixpkgs-cooldown/
    # nixpkgs.url = "https://flakehub.com/f/DeterminateSystems/nixpkgs-weekly/0.1";
    # nixpkgs-master.url = "nixpkgs";
    flake-parts = {
      url = "flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    flake-compat = {
      url = "github:edolstra/flake-compat";
      flake = false;
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #? generic nixos modules
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    home-manager = {
      url = "home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    nixos-hardware = {
      url = "nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #? rest nixos modules
    sops-nix = {
      url = "sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-vfio = {
      url = "github:j-brn/nixos-vfio";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    nixvirt = {
      url = "github:AshleyYakeley/NixVirt";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #? packages
    nix-cachyos-kernel = {
      url = "github:xddxdd/nix-cachyos-kernel/release";
      inputs.flake-parts.follows = "flake-parts";
      inputs.flake-compat.follows = "flake-compat";
    };
    nvf = {
      url = "github:notashelf/nvf";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-compat.follows = "flake-compat";
    };
    nixcord = {
      url = "github:4evy/nixcord";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.nixpkgs-packages.follows = "nixpkgs";
    };
    niri.url = "github:epireyn/niri-flake";
    hermes-agent = {
      url = "github:NousResearch/hermes-agent";
      inputs.flake-parts.follows = "flake-parts";
    };

    #? other systems
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.nmd.inputs.nixpkgs.follows = "nixpkgs";
    };
    openwrt-imagebuilder = {
      url = "github:astro/nix-openwrt-imagebuilder";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    dewclaw = {
      url = "github:MakiseKurisu/dewclaw";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      mkPkgs =
        system:
        import nixpkgs {
          inherit system;
          inherit
            ((import ./modules/nixpkgs.nix {
              inherit inputs;
              inherit (nixpkgs) lib;
            }).nixpkgs
            )
            config
            overlays
            ;
        };
      system = "x86_64-linux";
      pkgs = mkPkgs system;
      mkSpecialArgs = username: {
        inherit
          self
          inputs
          username
          ;
        flakePath = if username == "root" then "/root/config/nix" else "/home/${username}/config/nix";
      };

      mkHomeCfg = username: modules: {
        ${username} = inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          extraSpecialArgs = mkSpecialArgs username;
          modules = modules ++ [ ./home ];
        };
      };

      mkTestbed =
        modules:
        nixpkgs.lib.nixosSystem {
          specialArgs = mkSpecialArgs "ogurez";
          modules = [ ./hosts/vm/testbed.nix ] ++ modules;
        };
      niriToPlasma = {
        disabledModules = [ ./modules/desktop/manager/noctalia-niri.nix ];
        imports = [ ./modules/desktop/manager/plasma.nix ];
      };
    in
    {
      #? https://github.com/NixOS/nixpkgs/blob/dd04fdc9695de5d20a797338695de926900211c2/flake.nix#L64
      nixosConfigurations."ROG14" = nixpkgs.lib.nixosSystem {
        specialArgs = mkSpecialArgs "ogurez";
        modules = [ ./hosts/ROG14/configuration.nix ];
      };

      nixosConfigurations."NAS" = nixpkgs.lib.nixosSystem {
        specialArgs = mkSpecialArgs "admin";
        modules = [
          ./hosts/NAS/configuration.nix

          ./modules/swap.nix

          ./modules/services/network-filesystems/samba/nas.nix
          ./modules/services/youtube-music-sync.nix
          ./modules/services/link-downloader.nix
          ./modules/containers/podman.nix
          ({ pkgs, ... }: { environment.systemPackages = with pkgs; [ litecli ]; })
        ];
      };

      #? nixos-anywhere --flake ./nix#generic-VPS --phases kexec --generate-hardware-config nixos-facter ./nix/hosts/empty-facter.json --target-host <hostname>
      nixosConfigurations."generic-VPS" = nixpkgs.lib.nixosSystem {
        specialArgs = mkSpecialArgs "root";
        modules = [
          ./hosts/vps
          ./hosts/vps/disk-config.nix
          { hardware.facter.reportPath = ./hosts/empty-facter.json; }
        ];
      };

      #? the real ROG14 config in a VM
      nixosConfigurations."testbed" = mkTestbed [ ./hosts/vm/paravirt-spiced.nix ];
      nixosConfigurations."testbed-screenshot" = mkTestbed [ ./hosts/vm/testbed-screenshot.nix ];
      nixosConfigurations."testbed-vfio" = mkTestbed [ ./hosts/vm/niri-sunshined-vfio.nix ];
      nixosConfigurations."testbed-plasma" = mkTestbed [
        ./hosts/vm/paravirt-spiced.nix
        niriToPlasma
      ];
      nixosConfigurations."testbed-plasma-vfio" = mkTestbed [
        ./hosts/vm/kde-sunshined-vfio.nix
        niriToPlasma
      ];

      nixosConfigurations."droidvm" = nixpkgs.lib.nixosSystem {
        specialArgs = mkSpecialArgs "ogurez";
        modules = [ ./hosts/android/droidvm.nix ];
      };

      #? https://github.com/NixOS/nixpkgs/tree/master/nixos/modules/installer/cd-dvd
      nixosConfigurations."minimalIso-${system}" = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = mkSpecialArgs "nixos";
        modules = [ ./hosts/iso/minimal-combined.nix ];
      };
      nixosConfigurations."plasmaIso-${system}" = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = mkSpecialArgs "nixos";
        modules = [
          ./hosts/iso/plasma-combined.nix
          ({ username, ... }: {
            home-manager.users.${username}.imports = [
              ./home/shell

              ./home/desktop/manager/plasma.nix

              ./home/gui/terminal.nix
              ./home/gui/browser/firefox.nix
            ];
          })
        ];
      };

      #? nix run ./nix#checks.x86_64-linux.<name>.driver --offline
      checks.${system} = {
        circus = import ./tests/circus.nix { inherit pkgs; };
      }
      // import ./tests/nas-apps { inherit pkgs self; };

      homeConfigurations = nixpkgs.lib.attrsets.mergeAttrsList [
        (mkHomeCfg "nixos" [
          ./shared/nix.nix
          ./shared/nh.nix

          ./home
          ./home/shell/minimal.nix
          ./home/shell/neovim.nix
        ])
      ];

      nixOnDroidConfigurations.default = inputs.nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = mkPkgs "aarch64-linux";
        extraSpecialArgs = mkSpecialArgs "nix-on-droid" // {
          flakePath = "/data/data/com.termux.nix/files/home/config/nix";
        };
        modules = [ ./hosts/android/nix-on-droid.nix ];
      };

      devShells.${system} = {
        python =
          let
            pythonPkg = pkgs.python315;
          in
          pkgs.mkShell {
            #? nix develop ~/config/nix#python
            packages = with pkgs; [
              (pythonPkg.withPackages (
                python-pkgs: with python-pkgs; [
                  uv
                  ruff
                ]
              ))
              hatch
            ];
            shellHook = ''
              echo "🐍 Welcome to the Python ${pythonPkg.version} devShell!"
              zsh; exit
            '';
          };
        rust = pkgs.mkShell {
          RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
          buildInputs = with pkgs; [
            cargo
            rustc
            rustfmt
            clippy
            rust-analyzer
          ];
          packages = with pkgs; [
            evcxr
          ];

          shellHook = ''
            echo "🦀 Welcome to the Rust ${pkgs.rustc.version} devShell!"
            zsh; exit
          '';
        };
      };

      packages.${system} = {
        #? nix {build,run} ./nix# <tab>
        default = self.packages.${system}.testbed;
        testbed = self.nixosConfigurations."testbed".config.system.build.vm;
        testbed-vfio = self.nixosConfigurations."testbed-vfio".config.system.build.vm;
        testbed-plasma = self.nixosConfigurations."testbed-plasma".config.system.build.vm;
        testbed-plasma-vfio = self.nixosConfigurations."testbed-plasma-vfio".config.system.build.vm;
        #? nix run ./nix#testbed-screenshot -- docs/screenshots/
        testbed-screenshot = pkgs.callPackage ./packages/testbed-screenshot.nix {
          vm = self.nixosConfigurations."testbed-screenshot".config.system.build.vm;
        };
        #? nix run ./nix#nas-screenshot -- docs/screenshots/
        nas-screenshot = pkgs.callPackage ./packages/nas-screenshot.nix {
          portal = self.nixosConfigurations.NAS.config.services.nginx.virtualHosts.portal.locations."/".root;
        };
        nixos-minimalIso = self.nixosConfigurations."minimalIso-${system}".config.system.build.isoImage;
        nixos-plasmaIso = self.nixosConfigurations."plasmaIso-${system}".config.system.build.isoImage;
        #? nix build ./nix#windows-bootstrapIso --out-link unattend-win10-iot-ltsc-vrt.iso
        windows-bootstrapIso = pkgs.callPackage ./packages/windows (
          let
            hmConfig = self.nixosConfigurations.ROG14.config.home-manager.users.ogurez;
          in
          {
            firefoxPolicies = hmConfig.programs.firefox.policies;
            firefoxProfileFiles = {
              userJs = hmConfig.home.file.".config/mozilla/firefox/default/user.js".source;
              userChrome = hmConfig.home.file.".config/mozilla/firefox/default/chrome/userChrome.css".source;
              search = hmConfig.home.file.".config/mozilla/firefox/default/search.json.mozlz4".source;
            };
            withNvidia = true;
            withTweaks = true;
            withAdditionalTweaks = true;
          }
        );

        kompas3d-study = pkgs.kdePackages.callPackage ./packages/kompas3d { edition = "study"; };
        kompas3d-study-fhs = pkgs.callPackage ./packages/kompas3d/fhs.nix {
          kompas = self.packages.${system}.kompas3d-study;
        };
        kompas3d = self.packages.${system}.kompas3d-study;
        kompas3d-fhs = self.packages.${system}.kompas3d-study-fhs;

        kompas3d-home = pkgs.kdePackages.callPackage ./packages/kompas3d { edition = "home"; };
        kompas3d-home-fhs = pkgs.callPackage ./packages/kompas3d/fhs.nix {
          kompas = self.packages.${system}.kompas3d-home;
        };

        kompas3d-viewer = pkgs.kdePackages.callPackage ./packages/kompas3d { edition = "viewer"; };
        kompas3d-viewer-fhs = pkgs.callPackage ./packages/kompas3d/fhs.nix {
          kompas = self.packages.${system}.kompas3d-viewer;
        };
        grdcontrol = pkgs.callPackage ./packages/grdcontrol.nix { };

        opencore = pkgs.callPackage ./packages/opencore { };

        dewclaw-env = pkgs.callPackage inputs.dewclaw {
          configuration = import ./hosts/router;
        };
        openwrt-vm = pkgs.callPackage ./packages/openwrt/vm.nix {
          baseImage = self.legacyPackages.${system}.openwrt-x86_64;
        };
        nix-toolkit = pkgs.callPackage ./packages/nix-toolkit.nix { specialArgs = mkSpecialArgs "root"; };
      }
      // pkgs.flakePackages;
      legacyPackages.${system} = {
        #! nix flake check: need to update patches every time
        telegram-desktop-patched = pkgs.callPackage ./packages/telegram-desktop-patched.nix { };
        ayugram-desktop-patched = pkgs.callPackage ./packages/telegram-desktop-patched.nix {
          telegram-desktop-client = pkgs.ayugram-desktop;
        };

        #! nix flake check: openwrt hash drifts
        openwrt-xiaomi_ax3600 = import ./packages/openwrt/xiaomi_ax3600.nix { inherit pkgs inputs; };
        openwrt-x86_64 = import ./packages/openwrt/x86_64.nix { inherit pkgs inputs; };
      };
      formatter.${system} = import ./treefmt.nix { inherit pkgs; };
    };
}

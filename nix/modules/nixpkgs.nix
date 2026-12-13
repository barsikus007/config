{ lib, inputs, ... }:
let
  #! харам, платные приложения
  paidApps = [
    "nvidia-x11"
    "nvidia-settings"

    "steam"
    "steam-unwrapped"

    "7zip-zstd"
    "uasm" # 7zz unfree dep
    "unrar"
    "corefonts"

    # "blender"
    # "cuda_cudart"
    # "cuda_nvcc"
    # "cuda_cccl"
    # "libcublas"
    # "cuda_nvrtc"
    # "libcusolver"
    # "libnvjitlink"
    # "libcusparse"

    #? for firefox
    # "libcurand"
    # "libcufft"
    # "cudnn"
    # "libnpp"

    # "cuda_nvml_dev"

    "vscode"
    "antigravity-cli"
    "discord"
    "discord-phoenix"
    "discord-phoenix-icons"
    "discord-phoenix-payload"
    "discord-phoenix-unwrapped"
    "bcompare"
    "obsidian"
    "xnconvert"
    "parsec-bin"

    "mprint"
    "hytale-launcher"

    # "grdcontrol"
    # "kompas3d-v24-full"
  ];
  allowUnfreePredicateGen = pkgs: pkg: builtins.elem (pkgs.lib.getName pkg) paidApps;

  autoFlakePackagesOverlay = _final: prev: {
    flakePackages =
      let
        flattenPkgs = prev.lib.concatMapAttrs (
          name: v:
          if prev.lib.isDerivation v then
            { ${name} = v; }
          else if prev.lib.isAttrs v then
            flattenPkgs v
          else
            { }
        );
      in
      flattenPkgs (
        prev.lib.filesystem.packagesFromDirectoryRecursive {
          inherit (prev) callPackage;
          directory = ../packages/auto;
        }
      );
  };
in
{
  nixpkgs.config.allowUnfreePredicate = allowUnfreePredicateGen inputs.nixpkgs;

  nixpkgs.overlays = [
    autoFlakePackagesOverlay
    (_final: prev: {
      #? https://github.com/gnif/LookingGlass/commits/master/
      #? KVMFR_VERSION 34: https://github.com/gnif/LGProtocol/blob/62b52724b63b6e179b8fb7e0c7c03e9a8b4e1636/include/LGProtocol/KVMFR.h#L41
      looking-glass-client = prev.looking-glass-client.overrideAttrs (
        finalAttrs: previousAttrs: {
          version = "B8-rc1";
          src = previousAttrs.src.override {
            rev = finalAttrs.version;
            hash = "sha256-ropEJC9+Gg85DS9XRuTb2IRGNNmUcA09Sy/cN6DTvZE=";
          };
          patches = [ ];
          buildInputs =
            previousAttrs.buildInputs
            ++ (with prev; [
              fuse3
              libunwind
              elfutils
              zstd
              libxcb
              usbredir
              libdecor
            ]);
        }
      );

      systemctl-tui = prev.systemctl-tui.overrideAttrs {
        #? colors patch
        #! https://github.com/rgwood/systemctl-tui/pull/136
        src = prev.fetchFromGitHub {
          owner = "rgwood";
          repo = "systemctl-tui";
          rev = "e03d1f0790d5fd7f4396f9d3ed13b4b230d6bb2e";
          hash = "sha256-IcnCL9v4JQUn+5YhqlqBNUBidA1bd1Uu7nAtgqeLp9k=";
        };
        cargoHash = "sha256-SJl0AMK2hMdiWaPC4oEbHf4v/Yse1FSlfYFfiqbmxBs=";
      };
    })
    (
      #? map "nixpkgs-*" flake inputs as attrs of pkgs
      _final: prev:
      builtins.mapAttrs
        (
          _pkgsName: pkgsInput:
          import pkgsInput {
            system = prev.stdenv.hostPlatform.system;
            config.allowUnfreePredicate = allowUnfreePredicateGen pkgsInput;
          }
        )
        (
          #! not the `|>` pipe operator: pedantix' parser rejects it as invalid nix
          lib.pipe inputs [
            (lib.attrsets.filterAttrs (inputName: _: lib.strings.hasPrefix "nixpkgs-" inputName))
            (lib.attrsets.mapAttrs' (
              inputName: input: {
                name = lib.strings.removePrefix "nixpkgs-" inputName;
                value = input;
              }
            ))
          ]
        )
    )
  ];
}

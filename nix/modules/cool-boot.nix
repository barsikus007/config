{
  lib,
  pkgs,
  inputs,
  ...
}:
{
  imports = [ inputs.bootvine.nixosModules.default ];

  #? to open the bootloader list, press any key
  boot.loader.timeout = 0;

  services.bootvine.enable = true;
  #? bootvine survives switch-root, and sysinit.target can pull it in again on activation
  systemd.services.bootvine.wantedBy = lib.mkForce [ ];
  services.kmscon = {
    enable = true;
    useXkbConfig = true;
    package = pkgs.kmscon.overrideAttrs (_: {
      version = "10.1.3";
      src = pkgs.fetchFromGitHub {
        owner = "kmscon";
        repo = "kmscon";
        tag = "v10.1.3";
        hash = "sha256-2iot/EFBMbYVIJEFV+3LBC22cbexuwQdVR6dopADRqg=";
      };
    });
    config = {
      #? Cascadia Code NF lacks the Bootvine spinner glyphs
      #? https://codeberg.org/wvhulle/bootvine/src/tag/v0.1.7/bootvine-screen/src/screen_settings/font_glyphs.rs#L102
      font-name = lib.mkForce "CaskaydiaMono Nerd Font Mono";
      font-size = lib.mkForce 0;
      multi-monitor = "largest"; # scaled
    };
  };
  fonts.packages = with pkgs; [ nerd-fonts.caskaydia-cove ];
}

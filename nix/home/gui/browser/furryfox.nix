{ pkgs, config, ... }:
#? stolen from https://github.com/Spliterash/nix-config/blob/78aec7fd5e0bca659c2e205fc7e1291b5d6e734b/home/soft/furryfox/furryfox.nix
let
  inherit (import ../../../lib { inherit pkgs; }) hicolorIcons;
  furryIcon = pkgs.fetchurl {
    name = "furryicon";
    #? https://e621.net/posts/5480197
    # url = "https://drive.usercontent.google.com/download?id=1DRqgAnzfJS2Q911biLPUOpd28HCH1F2A&export=download&authuser=0&confirm=t&uuid=04a8ef2f-a1db-4e6f-8ec4-71f45e5f4adb&at=AAINaILDKbY86gTaXEpyEDYpAKWR:1781380863359";
    # hash = "sha256-OQl0nr2HIFADLtFnSnwlMw4bsENlipuZJyAso02aPvU=";
    #? https://e621.net/posts/3523763
    url = "https://static1.e621.net/data/8f/2a/8f2a8f8adc45a7647cb3101d7c295160.png";
    hash = "sha256-UxK5froK6CQfwgwdCk716fY20hkb9jgMdGui8yZ+FY8=";
  };
  iconSizes = [
    "16x16"
    "32x32"
    "48x48"
    "64x64"
    "128x128"
    "256x256"
  ];
  furryIconCut =
    pkgs.runCommandLocal "furryfox-icon.png"
      {
        nativeBuildInputs = [ pkgs.imagemagick ];
        # } "magick ${furryIcon} -resize ${size} png:$out";
      }
      /* shell */ ''
        read -r W H < <(magick identify -format "%w %h\n" ${furryIcon})
        magick ${furryIcon} \
          -fill white -draw "ellipse 450,330 410,350 0,360" \
          -alpha set -fill none -fuzz 15% \
          -draw "color 0,0 floodfill" \
          -draw "color $((W-1)),0 floodfill" \
          -draw "color 0,$((H-1)) floodfill" \
          -draw "color $((W-1)),$((H-1)) floodfill" \
          -trim +repage \
          png:$out
      '';
in
{
  xdg.dataFile = hicolorIcons "firefox" furryIconCut iconSizes // {
    "applications/firefox.desktop".source = pkgs.runCommandLocal "furryfox.desktop" { } /* shell */ ''
      substitute \
        ${config.programs.firefox.finalPackage}/share/applications/firefox.desktop \
        "$out" \
        --replace-fail "Name=Firefox" "Name=FurryFox"
    '';
  };
}

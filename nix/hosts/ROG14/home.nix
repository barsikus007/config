{ lib, pkgs, ... }:
{
  imports = [
    ../../home
    ../../home/shell
    ../../home/shell/neovim-full.nix

    ../../home/ai
    ../../home/ai/agy.nix
    ../../home/ai/claude.nix

    ../../home/xdg/desktop.nix
    ../../home/xdg/base-dirs.nix

    ../../home/gui/syncthing.nix
    ../../home/gui/keepassxc.nix
    # ../../home/gui/quickshare.nix
    ../../home/gui/neovide.nix
    ../../home/gui/mpv.nix
    ../../home/gui/vscode.nix
    ../../home/gui/browser
    ../../home/gui/browser/firefox-cheburnet.nix
    ../../home/gui/social
    ../../home/gui/office.nix
    ../../home/gui/bcompare.nix
    ../../home/gui/vm.nix
    ../../home/gui/games/minecraft.nix
  ];

  xdg.configFile."kdeconnect/a217aee4b5454a40b7adac74647ab87d/kdeconnect_runcommand/config".text =
    let
      commands."1b650b77-dfe3-41da-affc-bcc89eb881cf" = {
        name = "Turn off monitors";
        command = "${lib.getExe pkgs.niri} msg action power-off-monitors";
      };
    in
    ''
      [General]
      commands=${builtins.toJSON "@ByteArray(${builtins.toJSON commands})"}
    '';
}

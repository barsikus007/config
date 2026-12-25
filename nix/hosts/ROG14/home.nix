{ lib, pkgs, ... }:
{
  imports = [
    ../../home/ai
    ../../home/ai/agy.nix
    ../../home/ai/claude.nix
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

{ pkgs, username, ... }:
{
  imports = [
    ../gui/games.nix
    # ../gui/vr.nix
  ];
  home-manager.users.${username}.imports = [ ../../home/gui/games/minecraft.nix ];

  environment.systemPackages = with pkgs; [
    flakePackages.hytale
    flakePackages.libspeedhack
  ];
}

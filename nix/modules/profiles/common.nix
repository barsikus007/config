{ username, ... }:
{
  imports = [
    ../../hosts/extra.nix

    ../nix-ld.nix
    ../swap.nix
    ../java.nix
    ../stylix.nix
    ../security.nix
    ../diagnostic.nix
  ];
  home-manager.users.${username}.imports = [
    ../../home
    ../../home/shell
    ../../home/shell/neovim-full.nix
    ../../home/xdg/base-dirs.nix
  ];
}

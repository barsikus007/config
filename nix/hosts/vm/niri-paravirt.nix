#! 2.2Gb
{
  imports = [
    ./.
    ../extra.nix
    ./paravirt-spiced.nix
    ../../modules/stylix.nix
    ../../modules/desktop/manager/niri.nix
  ];
}

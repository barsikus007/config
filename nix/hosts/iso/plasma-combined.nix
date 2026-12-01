{ lib, modulesPath, ... }:
#? default graphical-combined, but without gnome
#? https://github.com/NixOS/nixpkgs/blob/d12b35bebcf99fc088b15c115e0ada212c38ffa0/nixos/modules/installer/cd-dvd/installation-cd-graphical-combined.nix
let
  isoModulePath = modulesPath + "/installer/cd-dvd/installation-cd-graphical-combined.nix";
  isoModule = import isoModulePath { inherit lib; };
in
{
  imports = [
    isoModulePath
    ./.
  ];

  #! mkForce on individual keys leaves them in config.specialisation and still builds their toplevel
  specialisation = lib.mkForce (
    removeAttrs isoModule.specialisation [
      "gnome"
      "gnome_latest_kernel"
    ]
  );
}

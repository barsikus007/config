{ username, ... }:
{
  #? ../vm/vfio is bound to the ROG14 dGPU, so the host imports it
  imports = [
    ../containers
    ../vm
    ../vm/gui.nix
    ../gui/waydroid.nix
  ];
  home-manager.users.${username}.imports = [ ../../home/gui/vm.nix ];
}

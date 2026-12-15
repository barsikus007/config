{
  lib,
  pkgs,
  config,
  ...
}:
let
  inherit (config.hardware) facter;
in
#? without a Facter report, only AMD hosts import this module
lib.mkIf (facter.report == { } || facter.detected.graphics.amd.enable) {
  hardware.graphics = {
    #? Facter checks for a monitor, but headless VA-API also needs the drivers
    enable = true;
    extraPackages = [ pkgs.mesa.opencl ];
  };

  #? https://wiki.nixos.org/wiki/AMD_GPU#Radeon_500_series_(aka_Polaris)
  # ROCm 7 ignores ROC_ENABLE_PRE_VEGA on Polaris, so use Rusticl instead
  environment.variables.RUSTICL_ENABLE = "radeonsi";
}

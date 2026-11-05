{ lib, pkgs, ... }:
{
  services.lact =
    let
      ids = import ../ids.nix;
      gpuConfig = curveFile: {
        fan_control_enabled = false;
        nvidia_gpu_vf_curve = builtins.fromJSON (builtins.readFile curveFile);
      };
      efficiencyConfig = gpuConfig ./gpu-vf-curve-568mv-1100mhz.json;
      performanceConfig = gpuConfig ./gpu-vf-curve-650mv-1365mhz.json;
    in
    {
      enable = true;
      settings = {
        version = 7;
        daemon = {
          log_level = "info";
          admin_group = "wheel";
        };
        current_profile = "UV Efficiency";
        profiles = {
          "UV Efficiency".gpus.${ids.gpu.discrete.lactId} = efficiencyConfig;
          "UV Performance".gpus.${ids.gpu.discrete.lactId} = performanceConfig;
        };
      };
    };
  #? hides the dGPU from everything not allowed explicitly while it is on nvidia
  services.cardwired = {
    enable = true;
    settings = {
      #? also hides /dev/nvidiactl and nvidia_icd.json: otherwise every Vulkan app on the iGPU opens nvidiactl and pins the nvidia module
      experimental_nvidia_block = true;
    };
  };

  #? the stock nvidia-offload plus CARDWIRE_ALLOW, otherwise cardwire (Smart) hides the dGPU from what it launches
  hardware.nvidia.prime.offload.enableOffloadCmd = lib.mkForce false;
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "nvidia-offload" ''
      export CARDWIRE_ALLOW=1
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only
      exec "$@"
    '')
  ];
  systemd.services.lactd.serviceConfig.ExecStartPre = [
    "-${pkgs.coreutils}/bin/rm --force /run/lactd.sock"
    "${pkgs.coreutils}/bin/cp --remove-destination /etc/static/lact/config.yaml /etc/lact/config.yaml"
    "${pkgs.coreutils}/bin/chmod 644 /etc/lact/config.yaml"
  ];
}

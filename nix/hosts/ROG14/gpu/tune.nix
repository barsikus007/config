{
  lib,
  pkgs,
  config,
  ...
}:
let
  rm = lib.getExe' pkgs.coreutils "rm";
  install = lib.getExe' pkgs.coreutils "install";
  systemctl = lib.getExe' config.systemd.package "systemctl";
  busctl = lib.getExe' config.systemd.package "busctl";
in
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

  #? cardwire cannot revoke nvidia fds opened in hybrid mode
  systemd.user.services.xdg-desktop-portal-gnome = {
    overrideStrategy = "asDropin";
    environment = (import ../../../lib { inherit pkgs; }).igpuOnly;
    serviceConfig.Restart = "on-failure";
    #? the frontend can keep reporting zero sources after the backend comes back
    postStart = ''
      "${systemctl}" --user is-active --quiet xdg-desktop-portal.service || exit 0
      sources() {
        ${busctl} --user --auto-start=no --timeout=2s get-property \
          "$1" /org/freedesktop/portal/desktop "$2" AvailableSourceTypes
      }
      backend=$(sources org.freedesktop.impl.portal.desktop.gnome org.freedesktop.impl.portal.ScreenCast) || exit 0
      [ "$backend" != 'u 0' ] || exit 0
      frontend=$(sources org.freedesktop.portal.Desktop org.freedesktop.portal.ScreenCast) || exit 0
      [ "$frontend" = 'u 0' ] || exit 0
      "${systemctl}" --user --no-block try-restart xdg-desktop-portal.service || true
    '';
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
  #? keep activation from replacing lactd's writable config with a symlink
  environment.etc."lact/config.yaml".enable = false;
  systemd.services.lactd.serviceConfig.ExecStartPre = [
    "-${rm} --force /run/lactd.sock"
    "${install} --directory /etc/lact"
    "${install} --mode=0644 --no-target-directory ${
      config.environment.etc."lact/config.yaml".source
    } /etc/lact/config.yaml"
  ];
}

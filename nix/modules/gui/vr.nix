{
  pkgs,
  inputs,
  username,
  ...
}:
#? https://wiki.nixos.org/wiki/VR
{
  custom.persist.home.directories = [
    ".config/wayvr"
    ".config/wivrn"
  ];

  home-manager.users.${username}.xdg.configFile."wayvr/conf.d/zz-saved-config.json5".merge = {
    #? avoid DMA-BUF import failures with niri on AMD and WayVR on NVIDIA
    capture_method = "ScreenCopyCpu";
    handsfree_pointer = "None";
  };

  services.wivrn = {
    enable = true;
    openFirewall = true;
    autoStart = true;
    # package = pkgs.wivrn.override { cudaSupport = true; };
  };

  #? https://wiki.nixos.org/wiki/VR#SteamVR_autostart
  systemd.user.services.wayvr = {
    description = "WayVR desktop overlay for OpenXR/OpenVR";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      #? use stock nixpkgs to avoid rebuild triggered by niri overlay overriding xwayland-satellite
      ExecStart = "${
        inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.wayvr
      }/bin/wayvr --replace";
      Restart = "on-failure";
    };
  };
}

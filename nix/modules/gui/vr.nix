{ pkgs, inputs, ... }:
#? https://vronlinux.org/
#? https://wiki.nixos.org/wiki/VR
{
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
      ExecStart = "${inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.wayvr}/bin/wayvr --replace";
      Restart = "on-failure";
    };
  };
}

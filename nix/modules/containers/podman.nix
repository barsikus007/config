{
  lib,
  pkgs,
  username,
  ...
}:
{
  users.users.${username}.extraGroups = [ "podman" ];
  virtualisation.podman.enable = true;

  environment.systemPackages = with pkgs; [
    podman-tui
    podman-compose
  ];
  environment.sessionVariables = {
    DOCKER_HOST = lib.mkDefault "unix:///run/podman/podman.sock";
  };
}

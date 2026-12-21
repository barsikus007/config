{
  lib,
  pkgs,
  config,
  ...
}:
{
  imports = [
    #! not a drop-in:
    #? it failed to build random container (C slipstream-server)
    #? it failed to interpret some instructions (https://github.com/containers/podman/issues/28293)
    #? it lacks compose zsh completions
    ./podman.nix

    # (import ./docker.nix {
    #   inherit username;
    #   # rootless = true;
    # })
  ];
  virtualisation = {
    containers.registries.settings.unqualified-search-registries = [
      "docker.io"
      "ghcr.io"
      "quay.io"
      "mcr.microsoft.com"
    ];
    #? https://github.com/containers/podman/blob/main/rootless.md
    podman = {
      # create a `docker` alias for podman, to use it as a drop-in replacement
      dockerCompat = true;
      dockerSocket.enable = true;
      # required for containers under podman-compose to be able to talk to each other
      defaultNetwork.settings.dns_enabled = true;
    };
  };

  environment.sessionVariables = lib.mkIf config.virtualisation.podman.enable {
    DOCKER_HOST = "unix:///run/user/1000/podman/podman.sock";
  };

  environment.systemPackages = with pkgs; [
    distrobox

    lazydocker
    dive
    skopeo
  ];
}

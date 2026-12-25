{ username, ... }:
{
  imports = [
    ../network.nix
    ../proxy-client.nix
    #! needs sops secrets from the host
    ../wireguard/client.nix
    ../services/network-filesystems/samba/local-share.nix
  ];
  home-manager.users.${username}.imports = [ ../../home/gui/syncthing.nix ];
}

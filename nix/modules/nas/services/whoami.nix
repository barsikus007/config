{ lib, config, ... }:
{
  nas.apps.whoami.route = {
    portal = {
      section = "monitoring";
      order = 80;
      icon = "account-question";
    };
    inherit (config.services.whoami) port;
    authelia = false;
  };

  services.whoami.enable = lib.mkIf config.nas.apps.whoami.enable true;
}

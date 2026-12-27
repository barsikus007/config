#? the first migration used podman because nixpkgs lagged behind the live data
{
  config,
  lib,
  pkgs,
  ...
}:
let
  app = config.nas.apps.home-assistant;
in
{
  config = lib.mkMerge [
    {
      nas.apps.home-assistant = {
        user = "hass";
        allowUsers.${config.nas.user} = [ app.route.port ];
        #? keep the upstream sandbox and its Bluetooth and DHCP socket permissions
        hardening.profile = "off";
        route = {
          subdomain = "home";
          portal = {
            section = "dev";
            order = 20;
            name = "Home Assistant";
          };
          port = 8123;
          authelia = false;
        };
      };
    }
    (lib.mkIf app.enable {
      services.home-assistant = {
        enable = true;
        configDir = app.dataDir;
        #? in Settings > Automations & scenes, target light.living_room_monitor_lamp_ambilight in both automations
        #? at sunrise, Sunrise fades the lamp from 1% to 100% in white RGB [255, 255, 255] only if it was off
        #? at civil dusk, Sunshine fades it out only if on, color_mode rgb, white, brightness 255, no effects or music mode
        #? use input_number.sunrise_and_sunshine_fade_in_seconds for both transitions
        #! the old state trigger without from/to reset input_boolean.lamp_turned_on_by_sunrise_automation on brightness changes
        #? Yeelight sent brightness 3 and 255 without context.parent_id or context.user_id, so match the profile instead

        #? keep the existing configuration.yaml and its UI-managed includes
        config = null;
        #? the module disables doInstallCheck, changing the hash of the cached package
        # TODO: unstable
        package = pkgs.home-assistant.override {
          packageOverrides = final: prev: {
            #? yeelight 0.7.17 still requires flit_core < 4
            yeelight = prev.yeelight.override { flit-core = final.flit-core_3; };
          };
        };
        extraComponents = [
          "default_config"
          "google_translate"
          "marketplace"
          "met"
          "radio_browser"
          "xiaomi_ble"
          "yeelight"
        ];
      };
    })
  ];
}

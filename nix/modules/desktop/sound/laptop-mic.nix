{ config, username, ... }:
let
  inherit (import ../../../hosts/ROG14/ids.nix) mic;
in
{
  home-manager.users.${username}.imports = [ ../../../home/desktop/sound/laptop-mic.nix ];

  #? hw capture gain above +23.25 dB (Capture 54/63) clips at the ADC and no downstream
  #? plugin can undo it; capping the element in the ACP path makes that 100% on the slider,
  #? whatever volume wireplumber restores; ACP reads /etc before its own data dir
  #? boost shares the slider range, and volume-limit rejects 0, so it is pinned instead
  environment.etc."alsa-card-profile/mixer/paths/analog-input-internal-mic.conf".text = ''
    .include ${config.services.pipewire.package}/share/alsa-card-profile/mixer/paths/analog-input-internal-mic.conf

    [Element Capture]
    volume-limit = 54

    [Element Internal Mic Boost]
    volume = zero
  '';

  #? above 100% the slider adds software gain on top of the capped hw one
  services.pipewire.wireplumber.extraConfig."51-mic-max-volume"."monitor.alsa.rules" = [
    {
      matches = [ { "node.name" = mic.pipewireNode; } ];
      actions.update-props."channelmix.max-volume" = 1.0;
    }
  ];
}

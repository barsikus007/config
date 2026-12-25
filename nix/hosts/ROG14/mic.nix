{ config, username, ... }:
let
  mic = {
    pipewireNode = "alsa_input.pci-0000_04_00.6.analog-stereo";
    deviceProfile = "Internal Microphone";
    deviceDescription = "Ryzen HD Audio Controller Analog Stereo";
  };
in
{
  home-manager.users.${username} = {
    xdg.dataFile."easyeffects/autoload/input/${mic.pipewireNode}:${mic.deviceProfile}.json".text =
      builtins.toJSON
        {
          device = mic.pipewireNode;
          preset-name = "LaptopMic";
          device-profile = mic.deviceProfile;
          device-description = mic.deviceDescription;
        };

    services.easyeffects.extraPresets = {
      #? only defaults
      LaptopMic = {
        input = {
          blocklist = [ ];
          plugins_order = [
            "echo_canceller#0"
            "rnnoise#0"
            "speex#0"
            "compressor#0"
            "limiter#0"
          ];
          "echo_canceller#0"."noise-suppression".enable = false;
          "rnnoise#0"."enable-vad" = true;
          "speex#0" = {
            "enable-agc" = true;
            "enable-dereverb" = true;
            "vad".enable = true;
          };
          "compressor#0".mode = "Boosting";
          "limiter#0" = {
            #? output preset normalizes to ~-16 LUFS; without this the mic sat ~9 LU below it in recordings
            #? fixed gain instead of autogain, to keep the original sound
            "input-gain" = 12.0;
            "threshold" = -1.0;
            #? on by default, raises the ceiling back to 0 dBFS
            "gain-boost" = false;
            #? without it peaks between samples reached +2.7 dBFS on loud speech
            "oversampling" = "True Peak/16 bit";
          };
        };
      };
    };
  };

  #? too much hw capture gain clips at the ADC and no downstream plugin can undo it
  #? at +23.25 dB (Capture 54/63) normal speech peaks at ~-10 dBFS, point-blank speech clips
  #? +17.25 dB (46/63) adds 6 dB of headroom; capping the element in the ACP path makes that 100% on the slider,
  #? whatever volume wireplumber restores; ACP reads /etc before its own data dir
  #? boost shares the slider range, and volume-limit rejects 0, so it is pinned instead
  environment.etc."alsa-card-profile/mixer/paths/analog-input-internal-mic.conf".text = ''
    .include ${config.services.pipewire.package}/share/alsa-card-profile/mixer/paths/analog-input-internal-mic.conf

    [Element Capture]
    volume-limit = 46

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

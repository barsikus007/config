let
  inherit (import ../../../hosts/ROG14/ids.nix) mic;
in
{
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
}

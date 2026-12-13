_:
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
          "autogain#0"
          "limiter#0"
        ];
        "echo_canceller#0"."noise-suppression".enable = false;
        "rnnoise#0"."enable-vad" = true;
        "speex#0" = {
          #? denoise is on by default at -70 dB; stacked after rnnoise it cut
          #? whole bands and left metallic-sounding remnants, dereverb added more
          "enable-denoise" = false;
          "enable-agc" = true;
          "enable-dereverb" = false;
          "vad".enable = true;
        };
        "compressor#0".mode = "Boosting";
        #? output preset normalizes to ~-16 LUFS; without this the mic sat ~9 LU below it in recordings
        "autogain#0".target = -16.0;
        #? autogain pushes speech peaks past 0 dBFS
        "limiter#0".threshold = -1.0;
      };
    };
  };
}

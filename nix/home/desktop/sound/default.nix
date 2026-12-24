{
  services.easyeffects = {
    enable = true;
    #? https://github.com/Digitalone1/EasyEffects-Presets
    preset = "LoudnessEqualizer";
    extraPresets = {
      LoudnessEqualizer = builtins.fromJSON (
        builtins.readFile (
          builtins.fetchurl {
            url = "https://raw.githubusercontent.com/Digitalone1/EasyEffects-Presets/06662ef4f6c402f2f7b1f3cb92b68c5ca7e8cf63/LoudnessEqualizer.json";
            sha256 = "sha256-72Zk7ZJSTxRRZ1rbmDk8WYVv6oZyB1mSoNkXjOjmjVw=";
          }
        )
      );
      LoudnessCrystalEqualizer = builtins.fromJSON (
        builtins.readFile (
          builtins.fetchurl {
            url = "https://raw.githubusercontent.com/Digitalone1/EasyEffects-Presets/06662ef4f6c402f2f7b1f3cb92b68c5ca7e8cf63/LoudnessCrystalEqualizer.json";
            sha256 = "sha256-Ao5ewgk3daaH4vFG/2AabAElMuJRNP513GyrRGKW3RU=";
          }
        )
      );
      Disabled = {
        output = {
          blocklist = [ ];
          plugins_order = [ ];
        };
        input = {
          blocklist = [ ];
          plugins_order = [ ];
        };
      };
    };
  };
}

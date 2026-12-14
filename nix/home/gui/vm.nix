{
  programs.looking-glass-client = {
    enable = true;
    settings = {
      input = {
        escapeKey = "KEY_RIGHTALT";
      };
      #! https://github.com/gnif/LookingGlass/pull/1336
      egl.multisample = false;
      #? USB audio playback could stop mid-game on B8-rc1
      spice.usbAudio = false;
      win = {
        fullScreen = true;
      };
    };
  };
}

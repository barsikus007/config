{
  pkgs,
  inputs,
  options,
  ...
}:
let
  inherit (import ../../../lib { inherit pkgs; }) pinToIgpu;
in
{
  imports = [ inputs.nixcord.homeModules.default ];

  programs.nixcord = {
    enable = false;
    discord = {
      # enable = false;
      # branch = "canary";
      vencord.enable = true;
      commandLineArgs = [ "--enable-blink-features=MiddleClickAutoscroll" ];
      openASAR.enable = false;
      #! keep discord off the nvidia dGPU (see pinToIgpu)
      #? wrap nixcord's own default package, not pkgs.discord - nixcord re-overrides it with
      #? `branch`, which plain pkgs.discord does not accept
      package = pinToIgpu options.programs.nixcord.discord.package.default;
    };
    vesktop = {
      # enable = true;
      autoscroll.enable = true;
      #! same dGPU grab as discord (see pinToIgpu)
      package = pinToIgpu pkgs.vesktop;
      settings = {
        customTitleBar = true;
        # also set default settings
        arRPC = true;
        splashColor = "rgb(239, 239, 240)";
        splashBackground = "rgb(32, 32, 36)";
      };
    };
    dorion = {
      # enable = true;
      #! parameters untested, waiting for dorion to have voice chat support

      # blur = "acrylic";
      # cacheCss = true;

      # blurCss = true;
      updateNotify = false;
      # useNativeTitlebar = true;
      # disableHardwareAccel = true;
    };
    config = {
      disableMinSize = true;
      plugins = {
        #? restrictions
        fakeNitro.enable = true;
        webScreenShareFixes.enable = true;
        showHiddenChannels.enable = true;
        showConnections.enable = true;
        silentTyping.enable = true;
        forceOwnerCrown.enable = true;
        platformIndicators.enable = true;
        permissionFreeWill.enable = true;
        #! breaks loading for now
        # noMosaic.enable = true;
        voiceMessages.enable = true;
        biggerStreamPreview.enable = true;
        greetStickerPicker.enable = true;
        volumeBooster.enable = true;
        betterYouTubeEmbeds.enable = true;

        #? additions
        shikiCodeblocks.enable = true;
        reverseImageSearch.enable = true;
        # messageLogger.enable = true;

        #? tweaks
        noF1.enable = true;
        betterGifAltText.enable = true;
        alwaysTrust.enable = true;
        quickReply.enable = true;
        previewMessage.enable = true;
        pictureInPicture.enable = true;
        copyUserUrls.enable = true;

        #? idk
        alwaysAnimate.enable = true;
        secretRingToneEnabler.enable = true;
      };
    };
  };
}

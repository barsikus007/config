{
  lib,
  brotli,
  buildFHSEnv,
  fetchurl,
  makeDesktopItem,
  stdenvNoCC,
  writeShellScript,
  sunbirdHome ? null,
  sunbirdLoader ? null,
}:
let
  pname = "discord-phoenix";
  version = "2.0.1";
  unwrapped = stdenvNoCC.mkDerivation {
    pname = "${pname}-unwrapped";
    inherit version;

    src = fetchurl {
      url = "https://development.dl2.discordapp.net/distro/phoenix/development/linux/x64/${version}/full.distro";
      hash = "sha256-HBLOjhvHxbapC8wt4s+F9R3gOUfHZTjxF+Q3zo+lI9c=";
    };

    nativeBuildInputs = [ brotli ];
    dontUnpack = true;
    dontStrip = true;
    dontPatchELF = true;

    installPhase = ''
      runHook preInstall

      mkdir "$out"
      brotli --decompress --stdout "$src" |
        tar --extract --directory "$out" --strip-components=1 files
      test -x "$out/bin/${pname}"

      runHook postInstall
    '';

    meta = {
      description = "Discord's native Phoenix client";
      homepage = "https://discord.com/";
      license = lib.licenses.unfree;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
  desktopItem = makeDesktopItem {
    name = pname;
    desktopName = if sunbirdLoader == null then "Discord Phoenix" else "Discord Phoenix (Sunbird)";
    exec = "${pname} %U";
    icon = "com.discord.libdiscord";
    mimeTypes = [ "x-scheme-handler/discord" ];
    categories = [
      "Network"
      "InstantMessaging"
    ];
    startupWMClass = "com.discord.libdiscord";
  };
in
buildFHSEnv {
  inherit pname version;

  targetPkgs =
    p: with p; [
      stdenv.cc.cc.lib
      alsa-lib
      libpulseaudio
      libxkbcommon
      wayland
      vulkan-loader
      libGL
      pipewire
      libva
      nspr
      nss
      cairo
      cups
      expat
      libgbm
      libx11
      libxext
      libxcomposite
      libxdamage
      libxfixes
      libxrandr
      pango
      libdrm
      libxcb
      libxshmfence
      libxtst
      libxscrnsaver
      libxcursor
      libxrender
      libxi
      gtk3
      glib
      dbus
      systemdLibs
      libnotify
      pciutils
      fontconfig
      freetype
      #? sunbird dlopens libcurl.so.4 for its plugin catalog
      curl.out
    ];

  runScript = writeShellScript "${pname}-launch" ''
    ${lib.optionalString (sunbirdHome != null) ''
      export PHOENIX_HOME=${lib.escapeShellArg sunbirdHome}
    ''}
    ${lib.optionalString (sunbirdLoader != null) ''
      export LD_PRELOAD="${sunbirdLoader}/lib/libphoenix.so''${LD_PRELOAD:+:$LD_PRELOAD}"
    ''}
    exec "${unwrapped}/bin/${pname}" "$@"
  '';

  extraInstallCommands = ''
    mkdir "$out/share"
    ln --symbolic "${desktopItem}/share/applications" "$out/share/applications"
    ln --symbolic "${unwrapped}/share/icons" "$out/share/icons"
  '';

  passthru = { inherit unwrapped; };
  meta = unwrapped.meta // {
    mainProgram = pname;
  };
}

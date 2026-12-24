{
  lib,
  fetchFromGitHub,
  buildDotnetModule,
  copyDesktopItems,
  dotnetCorePackages,
  fontconfig,
  imagemagick,
  libGL,
  libice,
  libsm,
  libx11,
  libxcursor,
  libxi,
  libxrandr,
  makeDesktopItem,
}:
#? also for chiaki-ng:
# python3 -c "
# import urllib.request, struct, base64
# data = urllib.request.urlopen('ftp://192.168.1.105:2121/system_data/settings/system.dat').read()
# pos = data.find(struct.pack('<I', 0x07800500))
# raw = data[pos+8:pos+16]
# print('hex (LE):', raw.hex())
# print('hex (BE):', raw[::-1].hex())
# print('base64:  ', base64.b64encode(raw[::-1]).decode())
# "
let
  version = "1.2.9";
in
buildDotnetModule {
  inherit version;
  pname = "pkg-sender";
  src = fetchFromGitHub {
    owner = "Loopayeh";
    repo = "pkg-sender";
    tag = "v${version}";
    hash = "sha256-xteQS6glAD8zNPd1yTkTpyOTMU63aTms8ZzTGYMx91c=";
  };
  postPatch = ''
    substituteInPlace LoopDPI.Core/Ps4Installer.cs \
      --replace-fail 'if (await IsGoldHenOnlineAsync(ip)) return "goldhen";' \
                     'if (await TcpOnlyAsync(ip, 2121) == "open") return "goldhen";' \
      --replace-fail 'if (await CanConnectPayloadPortAsync(ip)) return "goldhen";' "" \
      --replace-fail 'listener.Bind(new IPEndPoint(IPAddress.Any, 0));' \
                     'try { listener.Bind(new IPEndPoint(IPAddress.Any, 9897)); } catch { listener.Bind(new IPEndPoint(IPAddress.Any, 0)); }'
  '';
  nativeBuildInputs = [
    copyDesktopItems
    imagemagick
  ];
  postInstall = ''
    icons="$out/share/icons/hicolor/512x512/apps/"
    mkdir --parents "$icons"
    magick "$src/library/Assets/logo.png" -resize 512x512 "''${icons}pkgsender.png"
  '';
  desktopItems = [
    (makeDesktopItem {
      name = "pkgsender";
      categories = [
        "Utility"
        "Network"
      ];
      desktopName = "PKG Sender";
      exec = "PkgSender";
      genericName = "PS4 / PS5 Package Sender";
      icon = "pkgsender";
    })
  ];
  dotnet-runtime = dotnetCorePackages.runtime_8_0;
  dotnet-sdk = dotnetCorePackages.sdk_8_0;
  executables = [ "PkgSender" ];
  nugetDeps = ./deps.json;
  projectFile = "library/PkgSender.csproj";
  runtimeDeps = [
    fontconfig
    libice
    libsm
    libx11
    libxrandr
    libxcursor
    libxi
    libGL
  ];
  meta = {
    description = "PS4 / PS5 PKG LAN installer with multi-piece streaming support";
    homepage = "https://github.com/Loopayeh/pkg-sender";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "PkgSender";
  };
}

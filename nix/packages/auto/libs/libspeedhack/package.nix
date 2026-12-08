{
  lib,
  fetchFromGitHub,
  multiStdenv,
}:
#? https://github.com/NixOS/nixpkgs/pull/202212
multiStdenv.mkDerivation (finalAttrs: {
  pname = "libspeedhack";
  version = "0.1-x86-multilib";

  src = fetchFromGitHub {
    owner = "evg-zhabotinsky";
    repo = finalAttrs.pname;
    rev = finalAttrs.version;
    hash = "sha256-+ymV3hWeNtnaUBPkbELhloQ1UVf1vAwXnPOMj2aun54=";
  };

  patches = [
    ./fix_paths.patch
  ];

  postPatch = ''
    substituteInPlace ${finalAttrs.meta.mainProgram} --replace-fail %OUT% $out
  '';

  buildPhase = ''
    runHook preBuild
    make multilib
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir --parents $out/lib/64 $out/lib/32 $out/bin
    cp lib64/* $out/lib/64
    cp lib32/* $out/lib/32
    cp ${finalAttrs.meta.mainProgram} $out/bin
    runHook postInstall
  '';

  meta = {
    description = "A simple dynamic library to slowdown or speedup games on Linux";
    homepage = "https://github.com/evg-zhabotinsky/libspeedhack";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [
      tilcreator
      barsikus007
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "speedhack";
  };
})

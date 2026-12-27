{
  lib,
  stdenv,
  fetchurl,
  fetchFromGitHub,
  cereal,
  cmake,
}:

let
  version = "0.1.0";
  resolverBin = fetchurl {
    url = "https://github.com/ettom/dnshack/releases/download/v${version}/dnshackresolver-bin-v${version}";
    hash = "sha256-EIE2dMK/EFGPIeBi43VPwlMb19NUcDhtj6OxbSlaJoI=";
  };
in
stdenv.mkDerivation (finalAttrs: {
  inherit version;
  pname = "dnshack";
  src = fetchFromGitHub {
    owner = "ettom";
    repo = "dnshack";
    rev = "58bbba6d2873d3dfdb65699bf0376b1856e74b9f";
    hash = "sha256-KFzzPd1Yjko+aBST0yGC7KR4ENitT6fQqaaJZBAMGcs=";
  };
  patches = [
    ./restore-preload-and-resolver-path.patch
  ];
  postPatch = ''
    substituteInPlace dnshackbridge.cpp \
      --replace-fail '@RESOLVER_BIN@' "$out/bin/dnshackresolver"
  '';
  nativeBuildInputs = [ cmake ];
  buildInputs = [ cereal ];
  postInstall = ''
    install -m 755 -D ${resolverBin} $out/bin/dnshackresolver
  '';
  sourceRoot = "${finalAttrs.src.name}/dnshackbridge";
  meta = {
    description = "Android DNS resolution bridge for glibc under proot";
    homepage = "https://github.com/ettom/dnshack";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
})

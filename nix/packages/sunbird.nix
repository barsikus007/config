{
  lib,
  pkg-config,
  sqlite,
  stdenv,
  sunbird,
}:
sunbird.packages.${stdenv.hostPlatform.system}.sigscan.overrideAttrs (previousAttrs: {
  pname = "sunbird-loader";
  # the desktop runtime needs wit/, which the CLI source filter omits
  src = sunbird.outPath;

  nativeBuildInputs = previousAttrs.nativeBuildInputs ++ [ pkg-config ];
  buildInputs = (previousAttrs.buildInputs or [ ]) ++ [ sqlite ];
  cargoBuildFlags = [
    "--package"
    "phoenix-loader"
  ];
  cargoTestFlags = [ ];
  env = previousAttrs.env // {
    CARGO_PROFILE_RELEASE_LTO = "thin";
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
  };
  doCheck = false;

  postInstall = ''
    test -f "$out/lib/libphoenix.so"
  '';

  meta = removeAttrs previousAttrs.meta [ "mainProgram" ] // {
    description = "Sunbird plugin loader for Discord Phoenix";
    homepage = "https://github.com/sunbird-tools/sunbird";
    license = lib.licenses.eupl12;
    platforms = [ "x86_64-linux" ];
  };
})

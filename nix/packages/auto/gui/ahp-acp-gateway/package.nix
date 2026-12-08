{
  lib,
  stdenvNoCC,
  nodejs_24,
  importNpmLock,
  makeBinaryWrapper,
}:
let
  packageLock = lib.importJSON ./package-lock.json;
  nodeModules = importNpmLock.buildNodeModules {
    inherit packageLock;
    package = packageLock.packages."";
    nodejs = nodejs_24;
    derivationArgs.npmFlags = [ "--ignore-scripts" ];
  };
in
stdenvNoCC.mkDerivation {
  pname = "ahp-acp-gateway";
  inherit (packageLock.packages."node_modules/ahp-acp-gateway") version;

  nativeBuildInputs = [ makeBinaryWrapper ];
  dontUnpack = true;

  installPhase = ''
    runHook preInstall

    mkdir --parents "$out/lib" "$out/bin"
    cp --recursive --no-preserve=mode "${nodeModules}/node_modules" "$out/lib/"
    gateway="$out/lib/node_modules/ahp-acp-gateway/dist/src/gateway.js"

    # VS Code sends tkn and expects an ordinary snapshot when the gateway declines flow control
    substituteInPlace "$gateway" \
      --replace-fail "url.searchParams.get('token')" "(url.searchParams.get('token') ?? url.searchParams.get('tkn'))" \
      --replace-fail "throw new RpcError(-32602, 'Windowed subscriptions are not implemented');" "// fall through to an ordinary subscription"

    ${lib.getExe nodejs_24} ${./patch.mjs} "$out/lib/node_modules/ahp-acp-gateway/dist/src"

    makeWrapper ${lib.getExe nodejs_24} "$out/bin/ahp-acp-gateway" \
      --add-flags "$out/lib/node_modules/ahp-acp-gateway/dist/src/cli.js"

    runHook postInstall
  '';

  meta = {
    description = "Agent Host Protocol gateway for ACP agents";
    homepage = "https://github.com/formulahendry/ahp-acp-gateway";
    license = lib.licenses.mit;
    mainProgram = "ahp-acp-gateway";
  };
}

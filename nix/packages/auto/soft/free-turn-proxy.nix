{
  lib,
  fetchFromGitHub,
  buildGoModule,
  nix-update-script,
}:
buildGoModule (finalAttrs: {
  pname = "free-turn-proxy";
  version = "5.1.0";
  src = fetchFromGitHub {
    owner = "hackdiaz-dev";
    repo = "free-turn-proxy";
    tag = "v${finalAttrs.version}";
    hash = "sha256-X1DY859WhkKpHbLrYiTg0PAJXvLLw2pO8bvLPWgTD8c=";
  };
  vendorHash = "sha256-lNyKQ64Pp+HDOas01fIB2tCkgeRzQ0uhzsIaHn7HBw4=";
  #? both binaries are named too generic to keep in PATH as is
  postInstall = ''
    mv $out/bin/client $out/bin/free-turn-proxy-client
    mv $out/bin/server $out/bin/free-turn-proxy-server
  '';
  #? same flags as upstream .goreleaser.yaml
  ldflags = [
    "-s"
    "-w"
    "-checklinkname=0"
    "-X"
    "main.version=${finalAttrs.version}"
  ];
  subPackages = [
    "cmd/client"
    "cmd/server"
  ];
  passthru.updateScript = nix-update-script { };
  meta = {
    description = "Proxy tunnel encapsulating UDP/TCP traffic over the TURN protocol";
    homepage = "https://github.com/hackdiaz-dev/free-turn-proxy";
    changelog = "https://github.com/hackdiaz-dev/free-turn-proxy/blob/v${finalAttrs.version}/CHANGELOG.md";
    #? MIT text plus a "you must be kind to bunnies" clause
    license = {
      free = true;
      fullName = "Happy Bunny License (HBL)";
      url = "https://github.com/hackdiaz-dev/free-turn-proxy/blob/v${finalAttrs.version}/LICENSE";
    };
    platforms = lib.platforms.unix ++ lib.platforms.windows;
    mainProgram = "free-turn-proxy-client";
  };
})

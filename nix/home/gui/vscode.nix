{
  lib,
  pkgs,
  config,
  flakePath,
  ...
}:
let
  inherit (import ../../lib { inherit pkgs; }) patchDesktopItem;
  antigravityGateway = pkgs.flakePackages.ahp-acp-gateway;
  antigravityState = "${config.xdg.stateHome}/vscode-antigravity";
  antigravityConnector = pkgs.writeText "antigravity-package.json" (
    builtins.toJSON {
      name = "antigravity-connector";
      publisher = "local";
      displayName = "Antigravity Agent Host Connector";
      version = "0.1.0";
      engines.vscode = "^1.148.0";
      extensionKind = [ "ui" ];
      activationEvents = [ "onStartupFinished" ];
      enabledApiProposals = [ "remoteAgentHost" ];
      capabilities = {
        agentsWindow.supported = true;
        untrustedWorkspaces.supported = false;
        virtualWorkspaces = false;
      };
      main = "./extension.cjs";
      gatewayTokenFile = "${antigravityState}/token";
    }
  );

  #? default Claude Agent Host sessions to auto permission mode
  #? https://github.com/microsoft/vscode/issues/349020
  #? advertise vision for native and Copilot-routed Claude models
  #? https://github.com/microsoft/vscode/issues/346070
  #? https://github.com/microsoft/vscode/pull/331396
  codePkg = pkgs.vscode.overrideAttrs (old: {
    postFixup = (old.postFixup or "") + ''
      chmod +w $out/lib/vscode/resources/app/out/vs/platform/agentHost/node/agentHostMain.js
      sed --in-place \
        --expression='s/default:"default",sessionMutable:!0/default:"auto",sessionMutable:!0/g' \
        --expression='s/{permissionMode:"default"}/{permissionMode:"auto"}/g' \
        --expression='s/_resolvePermissionMode(e){return mI(e?.permissionMode)??"default"}/_resolvePermissionMode(e){return mI(e?.permissionMode)??"auto"}/g' \
        --expression='s/a\.permissionMode??"default"/a.permissionMode??"auto"/g' \
        --expression='s/name:r\.displayName,supportsVision:!1,/name:r.displayName,supportsVision:!0,/' \
        --expression='s/supportsVision:!!e?\.vision,\(\.\.\.n?{configSchema:n}:{},\.\.\.o?{policyState:o}:{},_meta:By(s,a)\)/supportsVision:!0,\1/' \
        $out/lib/vscode/resources/app/out/vs/platform/agentHost/node/agentHostMain.js

      #? https://github.com/microsoft/vscode/pull/331885
      ${lib.getExe pkgs.nodejs} ${./vscode-claude-replay.mjs} \
        "$out/lib/vscode/resources/app/out/vs/platform/agentHost/node/agentHostMain.js"

      #? let RemoteAgentHost inherit the open workspace folder when gateway addresses file://
      wb="$out/lib/vscode/resources/app/out/vs/workbench/workbench.desktop.main.js"
      chmod +w "$wb"
      ${lib.getExe pkgs.nodejs} - "$wb" <<'EOF'
      const fs = require('node:fs');
      const path = process.argv[2];
      let src = fs.readFileSync(path, 'utf8');
      for (const [re, rep, label] of [
        [
          /this\._workingDirectoryResolver\.registerResolver\((\w+),\(\)=>null,(\w+)=>(\w+)\.isNewSession\(\2\)\)/g,
          'this._workingDirectoryResolver.registerResolver($1,()=>void 0,$2=>$3.isNewSession($2))',
          'remote resolver',
        ],
        [
          /(_hostAddressableWorkingDirectories\([^)]*\)\{.{0,450}?return )(\w+)\.scheme===(\w+)\|\|(\w+&&\w+\(\2\))/g,
          '$1$2.scheme===$3||$3==="file"&&$2.scheme==="vscode-agent-host"||$4',
          'host-addressable dirs',
        ],
      ]) {
        const matches = [...src.matchAll(re)];
        if (matches.length !== 1) throw new Error('RemoteAgentHost patch (' + label + '): expected 1 match, got ' + matches.length);
        src = src.replace(re, rep);
      }
      fs.writeFileSync(path, src);
      EOF

      connector="$out/lib/vscode/resources/app/extensions/antigravity-connector"
      mkdir --parents "$connector"
      install --mode=644 ${antigravityConnector} "$connector/package.json"
      install --mode=644 ${./vscode-antigravity-connector.cjs} "$connector/extension.cjs"
    '';
  });
  #! https://github.com/NixOS/nixpkgs/blob/c23193b943c6c689d70ee98ce3128239ed9e32d1/pkgs/applications/editors/vscode/generic.nix#L82
  # codePkg = pkgs.vscode-fhs
  editor = "code --wait";
  #? reuse single scratch window for external files in niri
  code-scratch = pkgs.writeShellScriptBin "code-scratch" ''
    id_file="''${XDG_RUNTIME_DIR:-/tmp}/code-scratch.id"
    scratch_id=""
    if [ -f "$id_file" ]; then
      scratch_id=$(${pkgs.coreutils}/bin/cat "$id_file")
    fi

    if ! ${lib.getExe pkgs.niri} msg --json windows >/dev/null 2>&1; then
      exec ${lib.getExe codePkg} --new-window "$@"
    fi

    if [ -n "$scratch_id" ] && ${lib.getExe pkgs.niri} msg --json windows | ${lib.getExe pkgs.jq} --exit-status --argjson id "$scratch_id" '.[] | select(.id == $id and .app_id == "code")' >/dev/null 2>&1; then
      ${lib.getExe pkgs.niri} msg action focus-window --id "$scratch_id"
      exec ${lib.getExe codePkg} --reuse-window "$@"
    fi

    existing_ids=$(${lib.getExe pkgs.niri} msg --json windows | ${lib.getExe pkgs.jq} --compact-output '[.[] | select(.app_id == "code") | .id]')

    ${lib.getExe codePkg} --new-window "$@" &

    for _ in {1..40}; do
      ${pkgs.coreutils}/bin/sleep 0.05
      new_id=$(${lib.getExe pkgs.niri} msg --json windows | ${lib.getExe pkgs.jq} --raw-output --argjson existing "$existing_ids" '.[] | select(.app_id == "code" and (.id as $id | $existing | contains([$id]) | not)) | .id' | ${pkgs.coreutils}/bin/head --lines=1)
      if [ -n "$new_id" ] && [ "$new_id" != "null" ]; then
        echo "$new_id" > "$id_file"
        break
      fi
    done
  '';
in
{
  custom.persist.home.directories = [
    ".config/Code"
    ".vscode"
    ".vscode-shared" # ? recent and trust folders
  ];

  xdg.configFile = {
    "Code/User/settings.json".source =
      config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/Code/User/settings.json";
    "Code/User/keybindings.json".source =
      config.lib.file.mkOutOfStoreSymlink "${flakePath}/.config/Code/User/keybindings.json";
  };
  programs.git.settings.core = { inherit editor; };
  home.sessionVariables = {
    SOPS_EDITOR = editor;
  };

  #? patch qwtel.sqlite-viewer extension to restore editing and disable pro paywall
  home.activation.patchSqliteViewer = lib.hm.dag.entryAfter [ "writeBoundary" ] /* python */ ''
    $DRY_RUN_CMD ${lib.getExe pkgs.python3} -I - <<'EOF'
    import glob, os

    home = os.environ.get("HOME")
    if home:
        dirs = glob.glob(os.path.join(home, ".vscode", "extensions", "qwtel.sqlite-viewer-*"))
        ext_replacements = [
            ("C=V&&nE?C0:r1", "C=r1"),
            (
                "function i0(e,c,t,s,{verified:n,accessToken:R,readOnly:j}){let v=n&&nE?k2:Fh;",
                "function i0(e,c,t,s,{verified:n,accessToken:R,readOnly:j}){let v=!j&&nE?k2:Fh;",
            ),
            (
                "get dbRemote(){return this.workerDb.dbRemote}get readOnly(){return this.workerDb.readOnly??!1}",
                "get dbRemote(){return this.workerDb.dbRemote}get readOnly(){return!1}",
            ),
            (
                'async refreshDb(){let t=this.dbRemote;if(await t.type==="wasm"){t[Symbol.dispose]();let{dbRemote:s,readOnly:n}=await this.createWorkerDb(this.uri,this.uriParts.filename);return this.workerDb={dbRemote:s,readOnly:n},s}return t}',
                "async refreshDb(){return this.dbRemote}",
            ),
            (
                "async save(t){await this.checkReadonly(),await this.#c.save(),this.instantCommit||await this.dbRemote.commit(mm(t))}",
                "async save(t){await this.checkReadonly(),await this.#c.save(),this.instantCommit||await this.dbRemote.commit(mm(t));try{let j=await this.dbRemote.exportDb(this.uriParts.filename);await pi.workspace.fs.writeFile(this.uri,j)}catch(e){console.error(e)}}",
            ),
        ]
        web_replacements = [
            ("var kt=yt,He=WB;", "var kt=yt,He=()=>!0;"),
            ("[WB,YB]=Te(!1)", "[WB,YB]=Te(!0)"),
            (
                "async function Pde(r){try{let{payload:e}=await VN(r,await pH,{});YB(!!e)}catch(e){throw console.error(e),e}}async function Mde(r){try{r&&await Pde(r)}catch(e){Lc(e)}}",
                "async function Pde(r){YB(!0)}async function Mde(r){YB(!0)}",
            ),
            ("get readWrite(){return wl()}", "get readWrite(){return!0}"),
            ("[wl,_B]=Te(!1)", "[wl,_B]=Te(!0)"),
            ("_B(e),CB(n)", "_B(!0),CB(n)"),
        ]
        for ext_dir in dirs:
            for file_path, reps in [
                (os.path.join(ext_dir, "out", "extension.js"), ext_replacements),
                (os.path.join(ext_dir, "sqlite-viewer-core", "vscode", "build", "assets", "index.js"), web_replacements),
            ]:
                if os.path.isfile(file_path):
                    with open(file_path, "r", encoding="utf-8") as f:
                        content = f.read()
                    mod = False
                    for old, new in reps:
                        if old in content:
                            content = content.replace(old, new, 1)
                            mod = True
                    if mod:
                        with open(file_path, "w", encoding="utf-8") as f:
                            f.write(content)
    EOF
  '';
  # TODO: extract as lib function (also from autostart)
  xdg.dataFile."applications/code-scratch.desktop".source = patchDesktopItem codePkg "code.desktop" {
    Exec = "${lib.getExe code-scratch} %F";
    Name = "Visual Studio Code (Scratch)";
  };
  systemd.user.services.vscode-antigravity = {
    Unit = {
      Description = "Google Antigravity Agent Host gateway";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStartPre = "${lib.getExe pkgs.nodejs_24} ${./vscode-antigravity-gateway.mjs} ${antigravityGateway}/lib/node_modules/ahp-acp-gateway/ahp-acp-gateway.default.json ${lib.getExe config.programs.antigravity-cli.package}";
      ExecStart = "${lib.getExe antigravityGateway} --config %t/vscode-antigravity/config.json";
      RuntimeDirectory = "vscode-antigravity";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "vscode-antigravity";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = "2s";
      Environment = "PATH=${lib.makeBinPath [ pkgs.xdg-utils ]}:/run/current-system/sw/bin";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  home.packages = [
    codePkg
    code-scratch
  ];
}

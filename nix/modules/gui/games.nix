{
  config,
  lib,
  pkgs,
  username,
  ...
}:
{
  imports = [
    ./obs.nix
    ./wine.nix
  ];
  home-manager.users.${username}.imports = [
    ../../home/gui/games
  ];

  custom.persist.home.directories = [
    ".config/heroic"
    ".config/r2modman" # TODO: electron
    ".config/r2modmanPlus-local"
    ".config/unity3d" # ? game saves
  ];

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    extraCompatPackages = with pkgs; [
      proton-ge-bin
      (
        #! https://github.com/ValveSoftware/steam-for-linux/issues/3453
        let
          hasDgpuUnit = if config.systemd.services ? dgpu-hybrid then "True" else "False";
          hasFastRam = if config.networking.hostName == "ROG14" then "True" else "False";
          numactlBin = lib.getExe' pkgs.numactl "numactl";
          systemctl = lib.getExe' pkgs.systemd "systemctl";
          systemd-run = lib.getExe' pkgs.systemd "systemd-run";
          gamemoded = lib.getExe' pkgs.gamemode "gamemoded";
          vulkaninfo = lib.getExe' pkgs.vulkan-tools "vulkaninfo";
          #? $1 pid, $2 its start time: another process reusing the pid must not release the dGPU
          dgpuRelease = pkgs.writeShellScript "dgpu-release" ''
            started() { local s; s=$(< "/proc/$1/stat") || return; s=''${s##*) }; set -- $s; echo "''${20}"; }
            [ "$(started "$1")" = "$2" ] || exit 0
            ${pkgs.coreutils}/bin/tail --pid="$1" --follow /dev/null
            exec ${systemctl} start dgpu-vfio.service
          '';
          gameDispatcher = /* python */ ''
            #!/usr/bin/env python3
            import configparser
            import os
            import shlex
            import subprocess
            import sys

            DIR = os.path.dirname(os.path.abspath(__file__))
            REAL_PROTON = os.path.join(DIR, ".proton-real")
            APPID = os.environ.get("SteamAppId", "")
            exe_name = os.path.basename(sys.argv[2]) if len(sys.argv) > 2 else ""

            # read ~/.config/steam-games.ini
            config_path = os.path.expanduser("~/.config/steam-games.ini")
            config = configparser.ConfigParser()
            if os.path.exists(config_path):
                config.read(config_path)

            cfg = (
                config[APPID]
                if APPID in config
                else config[exe_name]
                if exe_name in config
                else config["DEFAULT"]
                if "DEFAULT" in config
                else {}
            )

            # 1. GPU offload configuration
            gpu_pref = cfg.get("gpu", "auto")
            nvidia_active = os.path.isdir("/proc/driver/nvidia/gpus")
            #? "run" is Steam's install scripts (iscriptevaluator.exe), not the game
            is_game_run = len(sys.argv) > 1 and sys.argv[1] == "waitforexitandrun"

            #? use the host user manager, not the game's namespace or environment
            def run_on_host(command, timeout):
                return subprocess.run(
                    [
                        "${systemd-run}",
                        "--user", "--wait", "--pipe", "--collect", "--quiet",
                        "--service-type=exec", "--property=RuntimeMaxSec=140",
                        "--expand-environment=no", "--",
                    ] + command,
                    stdin=subprocess.DEVNULL,
                    capture_output=True,
                    text=True,
                    timeout=timeout,
                    check=False,
                )

            def abort(title, message):
                print(f"steam dispatcher: {message}", file=sys.stderr)
                try:
                    run_on_host([
                        "${lib.getExe pkgs.libnotify}", "--app-name=Steam",
                        "--icon=video-display", title, message,
                    ], timeout=5)
                except (OSError, subprocess.TimeoutExpired):
                    pass
                sys.exit(1)

            switched = False
            if is_game_run and gpu_pref == "nvidia" and not nvidia_active:
                switched = True
                if ${hasDgpuUnit}:
                    try:
                        started = run_on_host(
                            ["${systemctl}", "start", "dgpu-hybrid.service"],
                            timeout=60,
                        )
                        detail = (started.stdout + started.stderr).strip()
                    except (OSError, subprocess.TimeoutExpired) as error:
                        detail = str(error)
                else:
                    detail = "dgpu-hybrid.service is not defined on this host"
                nvidia_active = os.path.isdir("/proc/driver/nvidia/gpus")
                if not nvidia_active:
                    abort("NVIDIA not enabled", f"could not enable NVIDIA, the game was not started: {detail}")
                #? hand the dGPU back once this process (proton, the whole game) is gone; exec keeps the pid
                with open("/proc/self/stat") as stat:
                    started = stat.read().rsplit(") ", 1)[1].split()[19]
                #? a plain systemd-run fails in the container ("user scope bus via local transport"), so start it from the host
                released = run_on_host(
                    ["${systemd-run}", "--user", "--collect", "--quiet", "--",
                     "${dgpuRelease}", str(os.getpid()), started],
                    timeout=10,
                )
                if released.returncode != 0:
                    print(f"steam dispatcher: dGPU release not scheduled: {released.stderr.strip()}", file=sys.stderr)

            use_nvidia = nvidia_active and gpu_pref != "integrated"
            #? in Smart mode cardwire hides the dGPU from everything else; "0" also keeps it from adding the game to its own policy db
            os.environ["CARDWIRE_ALLOW"] = "1" if use_nvidia else "0"
            if use_nvidia:
                os.environ["__NV_PRIME_RENDER_OFFLOAD"] = "1"
                os.environ["__NV_PRIME_RENDER_OFFLOAD_PROVIDER"] = "NVIDIA-G0"
                os.environ["__GLX_VENDOR_LIBRARY_NAME"] = "nvidia"
                os.environ["__VK_LAYER_NV_optimus"] = "NVIDIA_only"

            if switched:
                #? pressure-vessel may have captured drivers before NVIDIA was enabled
                try:
                    devices = subprocess.run(
                        ["${vulkaninfo}", "--summary"],
                        capture_output=True, text=True, timeout=15, check=False,
                    )
                    vulkan_nvidia = devices.returncode == 0 and any(
                        line.split("=", 1)[0].strip() == "vendorID"
                        and line.split("=", 1)[1].strip().lower() == "0x10de"
                        for line in devices.stdout.splitlines() if "=" in line
                    )
                except (OSError, subprocess.TimeoutExpired):
                    vulkan_nvidia = False
                if not vulkan_nvidia:
                    abort("NVIDIA unavailable", "NVIDIA is enabled but unavailable in this game container. Restart Steam and launch the game again.")

            cmd = [REAL_PROTON] + sys.argv[1:]
            if not is_game_run:
                os.execv(REAL_PROTON, cmd)

            # 2. GameMode
            #? no libgamemodeauto in the container, so register proton itself: it lives as long as the game
            if cfg.getboolean("gamemode", fallback=False):
                try:
                    run_on_host(["${gamemoded}", f"--request={os.getpid()}"], timeout=10)
                except (OSError, subprocess.TimeoutExpired) as error:
                    print(f"steam dispatcher: gamemode unavailable: {error}", file=sys.stderr)

            if ${hasFastRam} and cfg.getboolean("fast_ram", fallback=False) and os.path.isdir("/sys/devices/system/node/node1"):
                cmd = ["${numactlBin}", "--preferred=1"] + cmd

            # 3. binary wrapper (e.g. gamescope) - only during actual game execution
            cmd = shlex.split(cfg.get("wrapper", "")) + cmd
            os.execvp(cmd[0], cmd)
          '';
        in
        proton-ge-bin.overrideAttrs (old: {
          steamDisplayName = "GE-Proton (Wrapped)";
          postFixup = (old.postFixup or "") + ''
            mv $steamcompattool/proton $steamcompattool/.proton-real
            cat << 'EOF' > $steamcompattool/proton
            ${gameDispatcher}
            EOF
            chmod +x $steamcompattool/proton
          '';
        })
      )
    ];
    package = pkgs.steam.override {
      extraPkgs =
        pkgs: with pkgs; [
          gamemode
          gamescope
        ];
      #? https://vronlinux.org/docs/distros/nixos/#steam-games-and-openvr-apps
      extraProfile = ''
        #? Allows Monado/WiVRn to be used
        export PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1
        #? Fixes timezones on VRChat
        # unset TZ
      '';
    };
    protontricks.enable = true;
    # gamescopeSession.enable = true;
  };

  programs.gamemode.enable = true;
  #? polkit rule of gamemode lets only this group set governor / split-lock
  users.users.${username}.extraGroups = [ "gamemode" ];
  programs.gamescope.enable = true;
  environment.systemPackages = with pkgs; [
    protonup-qt

    #? overlay like msi afterburner
    mangohud

    r2modman

    (heroic.override {
      extraPkgs = _pkgs: [
        gamescope
        gamemode
      ];
    })

    pince
  ];

  #? clicker with position remember
  services.crossmacro = {
    enable = true;
    users = [ username ];
  };
}

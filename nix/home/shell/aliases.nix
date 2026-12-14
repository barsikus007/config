{
  lib,
  pkgs,
  flakePath,
}:
let
  mkVpnAliases =
    {
      prefix,
      service,
      watchCommand,
    }:
    {
      "${prefix}u" = "sudo systemctl start ${service}";
      "${prefix}s" = "systemctl status ${service}";
      "${prefix}d" = "sudo systemctl stop ${service}";
      "${prefix}r" = "sudo systemctl restart ${service}";
      "${prefix}w" = watchCommand;
    };
  mkWgAliases =
    { wgExec, wgIface }:
    mkVpnAliases {
      prefix = wgExec;
      service = "wg-quick-${wgIface}";
      watchCommand = "sudo watch --color 'WG_COLOR_MODE=always ${wgExec} show'";
    };
in
rec {
  baseAliases = {
    #? https://askubuntu.com/a/22043
    #? https://superuser.com/a/1655578
    sudo = "sudo ";
    sudoe = "sudo env PATH=$PATH ";
    editor = "nano";
    grep = "grep --color=auto";
    grp = "grep --fixed-strings --ignore-case --line-number --context 7";
    c = "clear";
    h = "history";
    hf = "h | grp";
    ls = "ls --group-directories-first --color=auto --hyperlink";
    lls = ''\command ls'';
    l = "ls --format=vertical --classify --escape --human-readable";
    ll = "ls --format=long -g --all --classify --escape --human-readable";
    sshe = "editor ~/.ssh/config";
    nv = "editor $(fzf)";
    cu = "cd ${flakePath} && git pull && cd -";
    diff = "diff --color";
    cpr = "rsync --archive --compress --partial --info=progress2,stats1 --mkpath";
    #? https://www.cyberciti.biz/faq/unix-linux-check-if-port-is-in-use-command/
    open-ports = "sudo lsof -i -P -n | grep LISTEN";
    open-ports-netstat = "netstat --listening";
    throne-proxy-envs = "export HTTPS_PROXY='http://127.0.0.1:2080' ALL_PROXY='http://127.0.0.1:2080'";
  };
  networkTestAliases = {
    "1ip" = "wget --quiet --output-document - icanhazip.com";
    "2ip" = "curl --silent internet-lab.ru/ip";
    "22ip" = "curl --silent proxycheck.io/v3/$(2ip) | jq";
    "3ip" = "curl --silent ipinfo.io | jq";
    "4ip" = "curl --silent wtfismyip.com/json | jq";
    speedtest = "curl https://spd-rudp.hostkey.ru/files/100mb.bin --output /dev/null";
    speedtest-as-youtube = "curl --insecure --connect-to ::spd-rudp.hostkey.ru https://www.youtube.com/files/100mb.bin --output /dev/null";
  };
  dockerAliases = {
    lzd = "lazydocker";
    dsp = "docker system prune";
    dspa = "dsp --all";
    dc = "docker compose";
    dcu = "dc up --detach";
    dcub = "dcu --build";
    dcuo = "dcu --remove-orphans";
    dcup = "dc --file compose.prod.yaml up --detach";
    dcp = "dc ps";
    dcs = "dc stop";
    dcd = "dc down";
    dcl = "dc logs";
    dcr = "dc restart";
    dce = "dc exec -it";
  };
  # TODO: non ported
  pythonAliases = {
    pipi = "uv pip install --requirements requirements.txt || uv pip install --requirements pyproject.toml";
    pyvcr = "uv venv --allow-existing && source .venv/bin/activate && pipi";
    pyv = "source .venv/bin/activate || pyvcr";
    pyt = "ptpython";
    pyta = "pyt --asyncio";
  };
  npxAliases =
    let
      npxExec = "bunx";
    in
    {
      gemini-preview = "${npxExec} @google/gemini-cli@preview";
    };
  wgAliases = mkWgAliases rec {
    wgExec = "wg";
    wgIface = "${wgExec}0local";
  };
  awgAliases = mkWgAliases rec {
    wgExec = "awg";
    wgIface = "${wgExec}0";
  };
  xrayAliases =
    let
      service = "dae";
    in
    mkVpnAliases {
      inherit service;
      prefix = "xr";
      watchCommand = "journalctl --follow --unit=${service}";
    };
  otherAliases = {
    b = "btop";
    z = "zellij";
    st = "systemctl-tui";
    sst = "sudo systemctl-tui";
    zps = "zpool status -v";
    sex = "explorer.exe .";
    lzg = "lazygit";
    yt-dlp = "uvx --with mutagen yt-dlp";
    yt-dlpa = "yt-dlp --concurrent-fragments=16 --retries=inf";
    aria2ca = "aria2c --split=16 --max-connection-per-server=16 --continue";
    windows-must-die = ''killall --signal=KILL --regexp "(.*\.exe|msiexec)"'';
    windows-must-born = "virsh destroy win10; virsh start win10 && numactl --preferred=1 looking-glass-client; virsh shutdown win10";
    android-rsync-ssh = "cpr --insecure-links --delete --chmod=D0700,F0600 --no-owner --no-group storage/shared/Documents/Sync/home/.ssh/ ~/.ssh/";
    android-yt-dlpa = "cd ~/storage/downloads && yt-dlpa";
    qrencode-clipboard = "wl-paste --no-newline | qrencode --type=ANSIUTF8";
  };
  ezaAliases = {
    ezal = "eza --classify --binary --group --header --mounts --smart-group --group-directories-first --color-scale --icons=always --no-quotes --hyperlink=auto";
    ezall = "eza --classify --long --all --binary --group --header --mounts --smart-group --group-directories-first --color-scale --icons=always --no-quotes --hyperlink=auto";
    l = ezaAliases.ezal;
    ll = ezaAliases.ezall;
    llt = "ll --tree";
  };
  nvimAliases = {
    editor = "nvim";
    nv = ''nvim +"lua vim.schedule(function() vim.cmd('FzfLua oldfiles') end)"'';
    nvf = ''nvim +"lua vim.schedule(function() vim.cmd('FzfLua files') end)"'';
    nvg = ''nvim +"lua vim.schedule(function() vim.cmd('FzfLua live_grep') end)"'';
  };
  journalCtlAliases = {
    jctl = "journalctl";
    jctlb = "jctl --boot=0";
    jctld = "jctlb --dmesg";
    jctlf = "jctl --follow";
  };
  nixAliases = {
    iusenixbtw = "fastfetch";
    nu = "nix flake update --flake ${flakePath}";
    nuu = "nix flake update nixpkgs --override-input nixpkgs nixpkgs/$(nixos-version --hash)";
    nn = "nh os switch ${flakePath} --keep-going";
    nn-home = "nh home switch ${flakePath}";
    nd = "nh clean all";
    nr = "LD_PRELOAD=${pkgs.flakePackages.editline}/lib/libeditline.so.1 nix repl --file ${flakePath}/repl.nix";
    nr-home = "LD_PRELOAD=${pkgs.flakePackages.editline}/lib/libeditline.so.1 nh home repl ${flakePath}";
    nr-legacy = "LD_PRELOAD=${pkgs.flakePackages.editline}/lib/libeditline.so.1 nixos-rebuild repl --flake ${flakePath}";
    ne = "editor ${flakePath}";
    ndiff = "${lib.getExe pkgs.dix} diff ~/.local/state/nix/profiles/$(command ls --sort=time ~/.local/state/nix/profiles | fzf) ~/.local/state/nix/profiles/home-manager";
    nndiff = "${lib.getExe pkgs.dix} diff /nix/var/nix/profiles/$(command ls --sort=time /nix/var/nix/profiles/ | fzf) /nix/var/nix/profiles/system";
    ns = "nix-shell --packages";
    nss = "nix_shell_exec";
    ncode = "code --reuse-window $(nix eval --offline --file '<nixpkgs>' path)/pkgs/top-level/all-packages.nix";
    nix-ldd = "LD_LIBRARY_PATH=\${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$NIX_LD_LIBRARY_PATH ldd";
  };
  sharedAliases = lib.attrsets.mergeAttrsList [
    baseAliases
    networkTestAliases
    dockerAliases
    pythonAliases
    npxAliases
    wgAliases
    awgAliases
    xrayAliases
    otherAliases
    ezaAliases
    nvimAliases
    journalCtlAliases
  ];
  zshAliases = {
    #? https://bbs.archlinux.org/viewtopic.php?id=132830
    sudo = lib.mkForce "nocorrect sudo ";
    sudoe = lib.mkForce "nocorrect sudo env PATH=$PATH ";
    "?" = "type_colored_and_nix_truncate";
    "??" = "type_colored";
    history-cat = "nvim -R +'set filetype=bash' ~/.config/zsh/.zsh_history";
    history-edit = "code --reuse-window ~/.config/zsh/.zsh_history";
  };
}

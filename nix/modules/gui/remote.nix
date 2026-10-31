{
  lib,
  pkgs,
  config,
  username,
  ...
}:
let
  niri = lib.getExe pkgs.niri;
  jq = lib.getExe pkgs.jq;
  sleep = lib.getExe' pkgs.coreutils "sleep";
  kanshictl = lib.getExe' pkgs.kanshi "kanshictl";
  sunshine = config.systemd.user.services.sunshine.serviceConfig.ExecStart;
in
{
  environment.systemPackages = with pkgs; [ rustdesk-flutter ];

  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true; # ? needed for running on Wayland
    openFirewall = true;
  };
  #! sunshine.service WantedBy = graphical-session.target fix
  systemd.user.services.sunshine.unitConfig.ConditionUser = username;

  #? stop capture before removing iPad, otherwise Sunshine can fall back to a physical display
  systemd.user.services.sunshine-ipad = {
    description = "Sunshine on a temporary niri output for iPad";
    conflicts = [ "sunshine.service" ];
    requisite = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [
      "graphical-session.target"
      "sunshine.service"
    ];
    onSuccess = [ "sunshine.service" ];
    onFailure = [ "sunshine.service" ];
    unitConfig = {
      ConditionUser = username;
      OnFailureJobMode = "fail";
    };
    environment.PATH = lib.mkForce null;
    serviceConfig = {
      Type = "exec";
      RuntimeDirectory = "sunshine-ipad";
    };
    preStart = ''
      test "$(${kanshictl} status)" = 'Current profile: home-samsung'
      ${niri} msg --json outputs | ${jq} --exit-status '."HDMI-A-1".logical != null' >/dev/null
      ${niri} msg create-virtual-output --name iPad --width 1024 --height 768 --refresh-rate 60
      : > "$RUNTIME_DIRECTORY/created"

      #? wait for kanshi to apply the layout before Sunshine picks a display
      for _ in {1..30}; do
        if [ "$(${kanshictl} status)" = 'Current profile: home-samsung-ipad' ]; then
          ${niri} msg --json outputs | ${jq} --exit-status '.iPad.logical != null and ."HDMI-A-1".logical != null' >/dev/null
          exit 0
        fi
        ${sleep} 0.1
      done
      printf 'kanshi did not activate home-samsung-ipad\n' >&2
      exit 1
    '';
    script = ''
      #? niri reports output removal through WorkspacesChanged, even when no kanshi profile matches
      ${jq} '
        .WorkspacesChanged.workspaces // empty | map(.output) |
        if contains(["HDMI-A-1", "iPad"]) then empty else halt end
      ' < <(${niri} msg --json event-stream) &
      ${sunshine} output_name=iPad &
      wait -n
    '';
    postStop = ''
      if [ -f "$RUNTIME_DIRECTORY/created" ]; then
        ${niri} msg remove-virtual-output iPad
      fi
    '';
  };

  programs.moonlight-qt = {
    enable = true;
    capSysNice = true;
  };
}

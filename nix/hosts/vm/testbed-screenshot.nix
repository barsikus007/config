{
  lib,
  pkgs,
  username,
  ...
}:
#? boots headless, saves screenshots to $SHARED_DIR and powers off
#? run it with `nix run ./nix#testbed-screenshot`
{
  virtualisation.vmVariant.virtualisation = {
    forwardPorts = lib.mkForce [ ];
    qemu.options = [
      #! niri needs 3D acceleration
      "-device virtio-vga-gl,xres=1920,yres=1080"
      "-display egl-headless,rendernode=$RENDER_NODE"
      "-serial file:$SHARED_DIR/serial.log"
      "-no-reboot"
      #? the bar shows muted volume without a sound card
      "-audiodev none,id=sound"
      "-device virtio-sound-pci,audiodev=sound"
    ];
  };

  home-manager.users.${username}.programs.niri.settings.hotkey-overlay.skip-at-startup = true;

  environment.systemPackages = [ pkgs.fastfetch ];

  #? the script sets a fake date
  services.timesyncd.enable = lib.mkForce false;

  systemd.user.services.testbed-screenshot = {
    description = "Save desktop screenshots and power off";
    wantedBy = [ "graphical-session.target" ];
    after = [
      "graphical-session.target"
      "noctalia.service"
    ];
    unitConfig.ConditionUser = username;
    environment.PATH = lib.mkForce null;
    script = ''
      export PATH=/run/current-system/sw/bin:/etc/profiles/per-user/${username}/bin
      out=/tmp/shared
      trap 'journalctl --boot --no-pager > "$out/journal.log"; systemctl poweroff' EXIT

      #! future date breaks TLS, set it only after the plugins are fetched
      set_clock() {
        /run/wrappers/bin/sudo date --set '2077-04-20 13:37:40'
        sleep 2
      }
      shot() {
        for theme in dark light; do
          stylix-switch "$theme"
          sleep 5
          set_clock
          grim "$out/$1-$theme.png"
        done
        stylix-switch dark
      }

      #? wait for the wallpaper, bar and plugins
      sleep 30
      #? 1 and 2 are the named workspaces
      niri msg action focus-workspace 3
      #! it would switch the theme by the fake clock
      systemctl --user stop darkman
      set_clock
      #? "just now" in dolphin
      touch ~/.*/ ~/*/
      shot desktop

      niri msg action spawn -- wezterm --config font_size=10 start --always-new-process -- zsh -ic 'fastfetch; exec zsh'
      sleep 5
      niri msg action spawn -- dolphin
      until niri msg windows | grep --quiet org.kde.dolphin; do sleep 1; done
      #? stack it under the terminal
      niri msg action consume-or-expel-window-left
      sleep 15
      shot windows
    '';
  };
}

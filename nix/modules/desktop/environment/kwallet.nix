{
  lib,
  pkgs,
  config,
  ...
}:
{
  security.pam.services.login.kwallet.enable = true;
  security.pam.services.greetd.kwallet = lib.mkIf config.services.greetd.enable {
    enable = true;
    forceRun = true;
  };
  systemd.user.services.plasma-kwallet-pam =
    lib.mkIf (!config.services.desktopManager.plasma6.enable)
      {
        description = "Unlock kwallet from pam credentials";
        partOf = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        #! pam_kwallet_init forks ksecretd (a Qt GUI app), which SIGABRTs without WAYLAND_DISPLAY
        #! and leaves the wallet locked; niri exports it before reaching the target
        after = [ "graphical-session.target" ];
        serviceConfig = {
          Type = "simple";
          ExecStart = "${pkgs.kdePackages.kwallet-pam}/libexec/pam_kwallet_init";
          Slice = "background.slice";
          Restart = "no";
        };
      };
  xdg.portal.extraPortals = with pkgs; [ kdePackages.kwallet ];
  xdg.portal.config.common."org.freedesktop.impl.portal.Secret" = [ "kwallet" ];
  #? ensure it is disabled
  services.gnome.gnome-keyring.enable = false;

  environment.systemPackages = with pkgs; [
    kdePackages.kwalletmanager
    libsecret
  ];

  #? https://wiki.nixos.org/wiki/SSH_public_key_authentication#KDE
  #? add option to save passwords in kwallet
  environment.variables.SSH_ASKPASS_REQUIRE = "prefer";
  programs.ssh = {
    enableAskPassword = true;

    #? fallback for non-KDE
    askPassword = lib.getExe pkgs.kdePackages.ksshaskpass;
  };
}

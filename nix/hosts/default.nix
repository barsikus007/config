{
  pkgs,
  config,
  username,
  ...
}:
#? config for interactive hosts
#! 473Mb
{
  imports = [
    ./minimal.nix
    #! 17Mb
    ../shared/nh.nix
    #! 3Mb
    ../modules/copy-flake.nix
    #! 9Mb
    ../modules/shell
    #! 13Mb
    ../modules/shell/zsh.nix
  ];

  #! 216Mb
  environment.systemPackages = builtins.concatLists (
    map (pkgsList: import pkgsList { inherit pkgs; }) [
      ../shared/lists/00_essential.nix
      ../shared/lists/01_base.nix
    ]
  );

  #? don't forget to set a password with "passwd"
  users.users.${username} = {
    isNormalUser = true;
    uid = 1000;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = config.users.users.root.openssh.authorizedKeys.keys;
  };
  nix.settings.trusted-users = [ username ];

  #! 150Mb
  programs.yazi.enable = true;

  #! 40Mb
  programs.nano.enable = false;
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
  };
  environment.variables.VISUAL = "nvim";

  #? redundant x11 gui settings app
  hardware.nvidia.nvidiaSettings = false;
}

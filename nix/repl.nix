{
  #? nr --argstr configurationName "coolvm-niri"
  configurationName ? "ROG14",
}:
let
  flake = builtins.getFlake (toString ./.);
  nixos = flake.nixosConfigurations.${configurationName};
  inherit (nixos) config options;
in
nixos
// {
  c = config;
  inherit flake;
  lightThemeConfig = config.stylix-activationless.lightConfig or null;
  home = builtins.head (builtins.attrValues config.home-manager.users) // {
    inherit
      ((builtins.head (builtins.attrValues options.home-manager.users.valueMeta.attrs)).configuration)
      options
      ;
  };
}

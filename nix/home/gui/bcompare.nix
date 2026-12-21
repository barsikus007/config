{ pkgs, ... }:
{
  home.packages = with pkgs; [
    flakePackages.bcompare
    cifs-utils # to mount smb cause smb:// don't work
  ];
}

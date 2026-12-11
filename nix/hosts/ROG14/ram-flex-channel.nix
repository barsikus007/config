{ lib, pkgs, ... }:
let
  sratInitrd = pkgs.runCommand "rog14-srat.cpio" { } ''
    mkdir --parents kernel/firmware/acpi
    table=kernel/firmware/acpi/srat.aml
    ${lib.getExe pkgs.python3} ${./srat.py} "$table"
    touch --date=@1 "$table"
    printf '%s\n' "$table" | ${lib.getExe pkgs.cpio} --create --format=newc --owner=+0:+0 --reproducible --quiet > "$out"
  '';
in
{
  boot.initrd.prepend = [ "${sratInitrd}" ];
  boot.kernelParams = [ "numa_balancing=disable" ];
  environment.systemPackages = with pkgs; [ numactl ];
}

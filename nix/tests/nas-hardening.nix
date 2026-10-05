#? proves the two properties the compose -> NixOS move of Syncthing has to preserve:
#?   1. the unit sees only its own volumes, the way a container did
#?   2. the GUI port is bound to the app loopback address and never reachable from the LAN
#?
#? nix build ./nix#checks.x86_64-linux.nas-hardening
{ pkgs, host }:
let
  guiPort = 8384;
  #? must stay invisible inside the unit's mount namespace
  decoy = "/tank/storage/decoy";
in
pkgs.testers.runNixOSTest {
  name = "nas-hardening";
  nodes = {
    nas = {
      imports = [
        host
        ../modules/nas/services/syncthing.nix
      ];
      nas.apps.syncthing.enable = true;
      #? nsenter --mount alone would test the write outside the private user namespace
      systemd.services.syncthing.preStart = "${pkgs.coreutils}/bin/touch /tank/storage/sync/probe";
      systemd.tmpfiles.rules = [ "d ${decoy} 0777 root root -" ];
      environment.systemPackages = [ pkgs.util-linux ];
      #! keep the guest small: the default test VM takes 1 GiB plus the host's core
      #! count, and two of those next to a nix build is enough to OOM a workstation
      virtualisation = {
        restrictNetwork = true;
        memorySize = 768;
        cores = 2;
        diskSize = 2048;
      };
    };
    #? only runs nc, so it gets the smallest guest the driver will boot
    lan.virtualisation = {
      restrictNetwork = true;
      memorySize = 512;
      cores = 1;
      diskSize = 1024;
    };
  };

  testScript = /* python */ ''
    start_all()
    nas.wait_for_unit("syncthing.service")
    #? syncthing-init applies insecureSkipHostCheck after the GUI starts listening
    nas.wait_for_unit("syncthing-init.service")

    with subtest("the GUI only listens on its loopback address"):
        request = "curl --fail --silent --show-error --connect-timeout 2 --max-time 4 http://syncthing:${toString guiPort}/rest/noauth/health"
        nas.succeed(f"setpriv --reuid syncthing --regid syncthing --clear-groups {request}")
        status, output = nas.execute(request)
        assert status == 28, (status, output)
        address = nas.succeed("getent ahostsv4 syncthing").split()[0]
        listeners = nas.succeed("ss --tcp --listening --numeric --no-header 'sport = :${toString guiPort}'")
        assert address.startswith("127.0.1.") and [s.split()[3] for s in listeners.splitlines()] == [f"{address}:${toString guiPort}"], listeners

    with subtest("LAN clients can sync but cannot connect to the GUI"):
        addr = lan.succeed("getent ahostsv4 nas").split()[0]
        lan.wait_for_open_port(22000, addr, timeout=60)
        assert lan.execute(f"nc -z -w 5 {addr} ${toString guiPort}")[0] == 1

    with subtest("the mount namespace only holds the declared volumes"):
        pid = nas.succeed("systemctl show --property=MainPID --value syncthing.service").strip()
        status = nas.succeed(f"cat /proc/{pid}/status")
        ids = {key: value.split() for key, value in (line.split(":", 1) for line in status.splitlines())}
        uid, gid = ids["Uid"][1], ids["Gid"][1]
        assert uid != "0" and uid == nas.succeed("id --user syncthing").strip()
        groups = "--groups=" + ",".join(ids["Groups"]) if ids["Groups"] else "--clear-groups"
        ns = f"nsenter --target {pid} --mount -- ${pkgs.util-linux}/bin/setpriv --reuid={uid} --regid={gid} {groups}"
        test = f"{ns} ${pkgs.coreutils}/bin/test"
        nas.succeed(f"{test} -d /tank/apps/syncthing")
        assert nas.succeed("id --group admin").strip() not in ids["Groups"]
        user_ns, host_ns = nas.succeed(f"stat --dereference --format=%d:%i /proc/{pid}/ns/user /proc/self/ns/user").split()
        assert user_ns != host_ns
        assert nas.succeed("stat --format=%U:%G /tank/storage/sync/probe").strip() == "admin:users"
        #? bound read-only so the unit can resolve names and read its own closure
        nas.succeed(f"{test} -d /nix/store", f"{test} -f /etc/passwd")
        #? everything else is simply absent, which ProtectSystem alone would not give
        nas.succeed("test -d ${decoy}")
        for path in ["${decoy}", "/home", "/var/lib", "/root"]:
            nas.succeed(f"{test} ! -e {path}")
  '';
}

#? untrusted zone: an app of br-untrusted reaches the internet, router DNS and `allow`, and nothing else
#? nodes: nas (192.168.1.1 LAN side, 198.51.100.1 outside), router (LAN host and DNS), inet (outside)
{
  host,
  lib,
  pkgs,
  bridged,
  ...
}:
let
  address =
    ip:
    lib.mkForce [
      {
        address = ip;
        prefixLength = 24;
      }
    ];
  mkNode = vlan: ip: services: {
    networking.firewall.enable = false;
    networking.interfaces.eth1.ipv4.addresses = address ip;
    virtualisation = {
      restrictNetwork = true;
      memorySize = 512;
      cores = 1;
      diskSize = 1024;
      vlans = [ vlan ];
    };
    systemd.services = services;
  };
  #? a tiny http server standing in for an app, a LAN host or the internet
  serve = port: body: {
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server ${toString port} --directory ${pkgs.writeTextDir "index.html" body}";
  };
  #? nspawn config of an app that answers on port 80
  appHttp = ip: body: {
    inherit ip;
    enable = true;
    route.port = 80;
    nspawn.config = {
      environment.systemPackages = [ pkgs.curl ];
      systemd.services.http = serve 80 body;
    };
  };
  forward = host: [
    {
      inherit host;
      app = 80;
    }
  ];
  udpServer = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig.ExecStart = "${udp}/bin/udpq";
  };
  #? a fixed-output build has network. it always fails, only its log matters
  fetch = pkgs.writeText "fetch.nix" ''
    { addr }:
    derivation {
      name = "fetch";
      system = "${pkgs.stdenv.hostPlatform.system}";
      builder = "/bin/sh";
      curl = builtins.storePath "${lib.getBin pkgs.curl}";
      inherit addr;
      args = [ "-c" "$curl/bin/curl --silent --max-time 4 http://$addr; echo; echo curl-exit $?; exit 1" ];
      outputHashMode = "flat";
      outputHashAlgo = "sha256";
      outputHash = "${lib.fakeSha256}";
    }
  '';
  udp = pkgs.writeScriptBin "udpq" ''
    #!${pkgs.python3}/bin/python3
    import socket, sys
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        if len(sys.argv) > 1:
            s.settimeout(4)
            s.sendto(b"q", (sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 53))
            try:
                print(s.recvfrom(100)[0].decode())
            except TimeoutError:
                # match curl's timeout code, not a traceback on the VM console
                sys.exit(28)
        else:
            s.bind(("0.0.0.0", 53))
            while True:
                _, peer = s.recvfrom(100)
                s.sendto(b"DNS-UDP-OK", peer)
  '';
in
pkgs.testers.runNixOSTest {
  name = "nas-apps-untrusted";
  nodes = {
    router =
      (mkNode 1 "192.168.1.2" {
        dns = serve 53 "DNS-OK";
        dns-udp = udpServer;
        lan = serve 80 "LAN-OK";
      })
      // {
        environment.systemPackages = [ udp ];
      };
    inet = mkNode 2 "198.51.100.2" { web = serve 80 "INET-OK"; };
    nas = {
      imports = [ bridged ];
      virtualisation = {
        #? inet and router supply the test networks, not the QEMU uplink
        restrictNetwork = true;
        vlans = [
          1
          2
        ];
        memorySize = 3072;
        cores = 2;
        diskSize = 4096;
      };
      networking.interfaces.eth1.ipv4.addresses = address "192.168.1.1";
      networking.interfaces.eth2.ipv4.addresses = address "198.51.100.1";
      #? a host service the firewall lets in, so only nas-zones can keep the zone out of it
      networking.firewall.allowedTCPPorts = [ 2222 ];
      systemd.services.hostprobe = serve 2222 "HOST-OK";
      nas.edge.routerIp = "192.168.1.2";
      nas.apps = {
        a = lib.recursiveUpdate (appHttp 2 "A-OK") {
          ports.tcp = forward 8080;
          ports.udp = [
            {
              host = 8053;
              app = 53;
            }
          ];
          allow = [ "u2:80" ];
          nspawn.config.systemd.services.dns-udp = udpServer;
        };
        b = appHttp 3 "B-OK" // {
          ports.tcp = forward 8081;
        };
        u1 = {
          enable = true;
          zone = "untrusted";
          ip = 2;
          allow = [ "a:80" ];
          nspawn.config.environment.systemPackages = [
            pkgs.curl
            udp
          ];
        };
        u2 = appHttp 3 "U2-OK" // {
          zone = "untrusted";
        };
      };
    };
  };

  testScript = /* python */ ''
    start_all()
    router.wait_for_open_port(53)
    router.wait_for_open_port(80)
    router.wait_for_unit("dns-udp.service")
    inet.wait_for_open_port(80)
    nas.wait_for_unit("nftables.service")
    nas.wait_for_unit("hostprobe.service")
    for c in ["a", "b", "u1", "u2"]:
        nas.wait_for_unit(f"container@{c}.service")
    for c in ["a", "b", "u2"]:
        nas.wait_until_succeeds(f"nixos-container run {c} -- curl --fail --silent --max-time 4 http://127.0.0.1:80")

    with subtest("nspawn keeps its leader in the app slice"):
        for c in ["a", "u1"]:
            pid = nas.succeed(f"machinectl show --property=Leader --value {c}").strip()
            cgroup = nas.succeed(f"cat /proc/{pid}/cgroup")
            assert f"/nas.slice/nas-{c}.slice/container@{c}.service/" in cgroup, cgroup

    def request(addr, guest="u1"):
        return f"nixos-container run {guest} -- curl --silent --max-time 4 http://{addr}"

    def blocked(addr, guest="u1"):
        status, output = nas.execute(request(addr, guest))
        assert status == 28, (guest, addr, status, output)

    with subtest("the LAN needs DNAT even with a route to the guest"):
        router.succeed("ip route add 10.100.0.0/24 via 192.168.1.1")
        assert "A-OK" in router.succeed("curl --silent --fail --max-time 4 http://192.168.1.1:8080")
        status, output = router.execute("curl --silent --max-time 4 http://10.100.0.2:80")
        assert status == 28, (status, output)

    with subtest("UDP DNAT delivers a reply to the LAN"):
        nas.wait_until_succeeds("nixos-container run a -- systemctl is-active dns-udp.service")
        assert "DNS-UDP-OK" in router.wait_until_succeeds("udpq 192.168.1.1 8053")
        status, output = nas.execute("nixos-container run u1 -- udpq 192.168.1.1 8053")
        assert status == 28, (status, output)

    with subtest("allowed destination: by name and by the host address after DNAT"):
        assert nas.succeed("sysctl --values net.bridge.bridge-nf-call-iptables").strip() == "1"
        assert "10.100.0.2" in nas.succeed("nixos-container run u1 -- getent hosts a")
        for addr in ["a:80", "192.168.1.1:8080"]:
            assert "A-OK" in nas.succeed(request(addr))

    with subtest("everything else of the trusted zone, the host and the LAN is dropped"):
        for port, body in [(2222, "HOST-OK"), (8081, "B-OK")]:
            assert body in router.succeed(f"curl --silent --fail --max-time 4 http://192.168.1.1:{port}")
        for addr in ["b:80", "192.168.1.1:8081", "192.168.1.1:2222", "10.100.1.1:2222", "192.168.1.2:80"]:
            blocked(addr)

    with subtest("a build started by a guest reaches the internet, not the host or the LAN"):
        def build(addr):
            status, output = nas.execute(
                f"nixos-container run u1 -- nix-build --option substitute false --no-out-link ${fetch} --argstr addr {addr} 2>&1"
            )
            assert status != 0 and "curl-exit" in output, output
            return output

        assert "INET-OK" in build("198.51.100.2:80")
        for addr in ["127.0.0.1:2222", "192.168.1.1:2222", "10.100.1.1:2222", "192.168.1.2:80", "10.100.0.3:80"]:
            output = build(addr)
            assert "-OK" not in output, (addr, output)

    with subtest("allow belongs to the app that declares it"):
        blocked("a:80", "u2")
        blocked("u2:80")
        assert "U2-OK" in nas.succeed(request("u2:80", "a"))
        blocked("u2:80", "b")
        blocked("b:80", "a")
        blocked("192.168.1.1:8081", "a")

    with subtest("DNS of the router and the internet pass"):
        assert "DNS-OK" in nas.succeed(request("192.168.1.2:53"))
        assert "DNS-UDP-OK" in nas.succeed("nixos-container run u1 -- udpq 192.168.1.2")
        assert "INET-OK" in nas.succeed(request("198.51.100.2:80"))
        assert "LAN-OK" in nas.succeed(request("192.168.1.2:80", "a"))
        assert "HOST-OK" in nas.succeed(request("192.168.1.1:2222", "a"))
        assert "INET-OK" in nas.succeed(request("198.51.100.2:80", "a"))
  '';
}

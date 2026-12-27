#? verifies the container network architecture:
#?   1. the internal bridge `br-srv` provides 10.100.0.1/24 and NAT
#?   2. systemd-nspawn apps (`nas.apps.<name>.nspawn`) get isolated IPs
#?   3. the registry resolves app names on the host through /etc/hosts
#?   4. only the Traefik loopback entrypoint listens on 8080 on the host
#?   5. Traefik routes directly to `http://<container-name>:<port>` by name
#?   6. only the proxy and named peers can connect to the backend
{ host, pkgs }:
let
  mockEnv = pkgs.writeText "edge.env" ''
    BOUNCER_KEY_TRAEFIK=test_key
  '';
in
pkgs.testers.runNixOSTest {
  name = "nas-network";
  nodes.nas = { lib, ... }: {
    imports = [
      host
      {
        #? Traefik rejects an empty certificatesResolvers table. nixpkgs adds the file provider after this step
        options.services.traefik.staticConfigOptions = lib.mkOption {
          apply =
            opts:
            removeAttrs opts [
              "certificatesResolvers"
              "providers"
            ];
        };
      }
    ];
    nas.apps.client = {
      enable = true;
      allow = [ "probe:8080" ];
    };
    nas.apps.peer.enable = true;
    nas.apps.client.units = [ ];
    nas.apps.peer.units = [ ];
    systemd.services = lib.genAttrs [ "netns-client" "netns-peer" ] (_: {
      wantedBy = [ "multi-user.target" ];
    });
    nas.edge.enable = true;
    #? test env file with dummy credentials
    nas.edge.environmentFiles = [ mockEnv ];

    #? dummy ACME credentials still trigger registration with Let's Encrypt. use the default TLS certificate
    services.traefik.staticConfigOptions.entryPoints.webSecure.http = {
      tls = lib.mkForce { };
      #? disable crowdsec middleware on entrypoint for the test so it does not block requests
      middlewares = lib.mkForce [ ];
    };
    services.traefik.dynamicConfigOptions.http.routers.api.tls = lib.mkForce { };
    #? resolve probe.nas.local to 127.0.0.1 on the host for the curl test
    networking.hosts."127.0.0.1" = [ "probe.nas.local" ];

    #? sample systemd-nspawn app on the server bridge, routed by its name
    nas.apps.probe = {
      enable = true;
      ip = 2;
      route.port = 8080;
      route.authelia = false;
      #? simple server returning probe response on port 8080
      nspawn.config.systemd.services.probe-server = {
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8080 --directory ${pkgs.writeTextDir "index.html" "PROBE-OK"}";
      };
    };
    virtualisation = {
      restrictNetwork = true;
      memorySize = 1024;
      cores = 2;
      diskSize = 3072;
    };
  };
  testScript = /* python */ ''
    nas.wait_for_unit("nftables.service")
    nas.wait_for_unit("container@probe.service")
    nas.wait_for_unit("netns-client.service")
    nas.wait_for_unit("netns-peer.service")
    nas.wait_for_unit("traefik.service")
    nas.wait_for_open_port(80, timeout=30)
    nas.wait_for_open_port(443, timeout=30)

    with subtest("the registry resolves the guest on its bridge"):
        assert "10.100.0.1/24" in nas.succeed("ip addr show dev br-srv")
        assert nas.succeed("getent ahostsv4 probe").split()[0] == "10.100.0.2"
        nas.succeed("nixos-container run probe -- ping -c 1 -W 2 10.100.0.1")

    with subtest("only Traefik and the named client can open the same guest port"):
        #? the bridge table must isolate the peers alone
        nas.fail("test -e /proc/sys/net/bridge")
        request = "curl --noproxy '*' --fail --silent --connect-timeout 2 --max-time 4 http://probe:8080"
        client = f"ip netns exec client {request}"
        nas.wait_until_succeeds(client, timeout=60)
        assert nas.succeed(client).strip() == "PROBE-OK"
        for origin in ["", "ip netns exec peer "]:
            status, output = nas.execute(origin + request)
            assert status == 28, (origin, status, output)

    with subtest("the client address alone does not grant access from another veth"):
        address = nas.succeed("getent ahostsv4 client").split()[0]
        nas.succeed("systemctl stop netns-client.service")
        nas.succeed(f"ip netns exec peer ip address add {address}/24 dev eth0")
        status, output = nas.execute(f"ip netns exec peer {request} --interface {address}")
        assert status == 28, (status, output)

    with subtest("the guest port stays off the host"):
        #? port 8080 listens inside the container namespace; the only host listener is the API entrypoint of traefik on its loopback address
        address = nas.succeed("getent ahostsv4 traefik").split()[0]
        listeners = nas.succeed("ss --tcp --listening --numeric --no-header 'sport = :8080'")
        assert address.startswith("127.0.1."), address
        assert [line.split()[3] for line in listeners.splitlines()] == [f"{address}:8080"], listeners

    with subtest("traefik routes incoming request to the container by name"):
        assert nas.succeed("curl --fail --silent --show-error --insecure --location --max-time 10 http://probe.nas.local:80").strip() == "PROBE-OK"
  '';
}

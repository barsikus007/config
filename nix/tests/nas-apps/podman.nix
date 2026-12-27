#? podman apps of nas.apps in a VM: a container in the netns of its app, uid map, ports from LAN, shared storage
#?
#? nix build ./nix#checks.x86_64-linux.nas-apps-podman.driver
{
  host,
  lib,
  pkgs,
  bridged,
  ...
}:
let
  #? serves / on 80 and the data dir on 22, root of the container writes a file into the data dir first
  image = pkgs.dockerTools.buildImage {
    name = "web";
    tag = "latest";
    copyToRoot = pkgs.buildEnv {
      name = "web-root";
      paths = [ pkgs.busybox ];
      pathsToLink = [ "/bin" ];
    };
    config.Cmd = [
      "/bin/sh"
      "-c"
      "echo nas-web-ready; echo made > /data/made; echo c > /tank/storage/d/c; httpd -p 22 -h /data; exec httpd -f -p 80 -h /"
    ];
  };

  #? the unit of a native app runs what the test puts into the data dir, inside the sandbox of the app
  runner = name: {
    path = [
      pkgs.coreutils
      pkgs.curl
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.runtimeShell} /tank/apps/${name}/cmd";
    };
  };
in
pkgs.testers.runNixOSTest (
  { nodes, ... }:
  {
    name = "nas-apps-podman";

    nodes = {
      nas = {
        #? the same as on the NAS: nftables firewall, docker loads br_netfilter and the bridge traffic goes through the hooks
        imports = [ bridged ];
        users.groups.g.gid = 700;
        nas.apps = {
          web = {
            enable = true;
            ip = 20;
            groups = [ "g" ];
            storage.d = "rw";
            allowUsers.admin = [ 22 ];
            ports.tcp = [
              80
              {
                host = 2222;
                app = 22;
              }
            ];
            container = {
              image = "web:latest";
              imageFile = image;
              volumes = [
                "/tank/apps/web:/data"
                "/srv/gfile:/gfile:ro"
              ];
            };
          };
          peer = {
            enable = true;
            allow = [ "web:80" ];
          };
          #? the name of peer is a prefix of this one, the netns of peer must not be taken for existing
          peer-ml.enable = true;
          w1 = {
            enable = true;
            storage.d = "rw";
          };
          w2 = {
            enable = true;
            storage.d = "rw";
          };
        };
        systemd.services = lib.genAttrs [ "peer" "w1" "w2" ] runner // {
          netns-peer-ml.wantedBy = [ "multi-user.target" ];
          #? omit the bridge dependency to force a failure after ip link add
          netns-retry = import ../../modules/nas/lib/netns.nix { inherit pkgs; } {
            name = "retry";
            bridge = "br-retry";
            ip = "192.0.2.2";
            gateway = "192.0.2.1";
            prefixLength = 24;
          };
        };
        systemd.tmpfiles.rules = [
          "d /tank/storage 0755 root root -"
          "d /tank/storage/other 2775 root users -"
          "f /srv/gfile 0640 root g - secret"
        ];

        virtualisation.docker.enable = true;

        virtualisation = {
          restrictNetwork = true;
          memorySize = 1536;
          cores = 2;
          diskSize = 4096;
        };
      };

      lan = {
        virtualisation = {
          restrictNetwork = true;
          memorySize = 512;
          cores = 1;
          diskSize = 1024;
        };
      };
    };

    testScript =
      let
        web = nodes.nas.nas.apps.web;
      in
      /* python */ ''
        start_all()

        def run_in(app, cmd):
            nas.succeed(f"echo '{cmd}' > /tank/apps/{app}/cmd")
            return f"systemctl start {app}"

        ready = "ip netns exec peer curl --fail --silent --max-time 4 http://web/data/made"
        invocation = "systemctl show --property=InvocationID --value podman-web.service"
        nas.wait_for_unit("nftables.service")
        nas.wait_for_unit("netns-peer-ml.service")
        nas.succeed("systemctl start netns-peer.service")
        nas.wait_for_unit("netns-peer.service")
        nas.wait_for_unit("podman-web.service")
        nas.wait_until_succeeds(ready)

        with subtest("the web process and its output belong to the app slice"):
            pid = nas.succeed("podman inspect --format '{{.State.Pid}}' web").strip()
            cgroup = nas.succeed(f"cat /proc/{pid}/cgroup")
            assert "/nas.slice/nas-web.slice/" in cgroup, cgroup
            nas.wait_until_succeeds("journalctl --no-pager _SYSTEMD_SLICE=nas-web.slice --grep='^nas-web-ready$'", timeout=30)

        with subtest("nas lists the stack, reads container output and restarts the app"):
            rows = {line.split()[0]: line.split()[1:] for line in nas.succeed("nas").splitlines()[1:]}
            assert set(rows) == {"web", "peer", "peer-ml", "w1", "w2"}, rows
            assert rows["web"] == ["trusted", "10.100.0.20", "podman", "active", "-"], rows
            assert "nas-web-ready" in nas.succeed("nas logs web")
            nas.fail("nas restart unknown")
            before = nas.succeed(invocation)
            nas.succeed("nas restart web")
            nas.wait_until_succeeds(ready)
            assert before != nas.succeed(invocation)

        with subtest("a netns whose name is a prefix of a running one is still made"):
            nas.wait_for_unit("netns-peer-ml.service")
            nas.succeed("test -e /run/netns/peer-ml")
            nas.succeed(run_in("peer", "true"))
            nas.succeed("test -e /run/netns/peer")
            parent = nas.succeed("systemctl show --property=Slice --value netns-peer-ml.service").strip()
            assert parent == r"nas-peer\x2dml.slice", parent
            assert nas.succeed("echo 'id --user --name' | nas sh peer").strip() == "peer"
            nas.succeed("echo 'curl --fail --silent http://web/data/made' | nas sh peer")

        with subtest("only the allowed native app reaches the container by name"):
            assert nas.succeed(ready).strip() == "made"
            nas.succeed(run_in("peer", "curl --fail --silent http://web/data/made > /tank/apps/peer/got"))
            assert nas.succeed("cat /tank/apps/peer/got").strip() == "made"
            for origin in ["", "ip netns exec peer-ml "]:
                status, output = nas.execute(origin + "curl --fail --silent --connect-timeout 2 --max-time 4 http://web/data/made")
                assert status == 28, (origin, status, output)

        with subtest("host access is limited to the named account and port"):
            request = "curl --fail --silent --connect-timeout 2 --max-time 4"
            assert nas.succeed(f"runuser --user admin -- {request} http://web:22/made").strip() == "made"
            for command in [f"{request} http://web:22/made", f"runuser --user admin -- {request} http://web:80/data/made"]:
                status, output = nas.execute(command)
                assert status == 28, (command, status, output)

        with subtest("a file made by root of the container belongs to the app account"):
            nas.succeed("test $(stat --format=%u:%g /tank/apps/web/made) = ${toString web.uid}:${toString web.gid}")

        with subtest("the container reads a file of the group of the app"):
            nas.succeed("test $(stat --format=%U:%G /srv/gfile) = root:g")
            assert nas.succeed("ip netns exec peer curl --fail --silent http://web/gfile").strip() == "secret"

        with subtest("a failed netns start leaves no veth or namespace and can retry"):
            nas.fail("systemctl start netns-retry.service")
            nas.fail("ip link show dev vb-retry")
            nas.succeed("test ! -e /run/netns/retry")
            nas.succeed("ip link add br-retry type bridge", "ip link set br-retry up")
            nas.succeed("ip address add 192.0.2.1/24 dev br-retry", "systemctl start netns-retry.service")
            assert "default via 192.0.2.1 dev eth0" in nas.succeed("ip --netns retry route show default")
            nas.succeed("systemctl stop netns-retry.service")

        with subtest("a name conflict does not remove another interface or namespace"):
            nas.succeed("ip link add vb-retry type dummy", "ip netns add retry")
            nas.fail("systemctl start netns-retry.service")
            nas.succeed("ip link show dev vb-retry", "ip --netns retry link show dev lo")

        with subtest("the container comes back after its netns restarts, the data stays"):
            nas.succeed("touch /tank/apps/web/marker")
            before = nas.succeed(invocation)
            nas.succeed("systemctl restart netns-web.service")
            nas.wait_for_unit("podman-web.service")
            nas.wait_until_succeeds(ready)
            assert before != nas.succeed(invocation)
            nas.succeed("test -e /tank/apps/web/marker")

        with subtest("docker restarts without touching the container"):
            before = nas.succeed(invocation)
            nas.succeed("systemctl restart docker.service")
            nas.succeed(ready)
            after = nas.succeed(invocation)
            assert before == after, "podman-web was restarted with docker"

        with subtest("the LAN reaches the app through the ports of the app"):
            for url in ["nas:80/data/made", "nas:2222/made"]:
                assert lan.wait_until_succeeds(f"curl --fail --silent http://{url}").strip() == "made"

        with subtest("apps write the area they declare and nothing around it"):
            nas.succeed("test $(stat --format=%U:%G:%a /tank/storage/d) = admin:users:755")
            nas.succeed(run_in("w1", "echo one > /tank/storage/d/f1"))
            nas.succeed("test -e /tank/storage/d/f1")
            nas.fail(run_in("w1", "touch /tank/storage/other/x"))
            nas.fail("test -e /tank/storage/other/x")

        with subtest("what the apps write belongs to the owner of the storage on disk"):
            nas.succeed("test $(stat --format=%U:%G /tank/storage/d/f1) = admin:users")
            nas.wait_until_succeeds("test -e /tank/storage/d/c")
            nas.succeed("test $(stat --format=%U:%G /tank/storage/d/c) = admin:users")
            nas.succeed("test $(stat --format=%U:%G:%a /tank/storage/d) = admin:users:755")

        with subtest("a second writer of the area appends to the file of the first and removes it"):
            nas.succeed(run_in("w2", "echo two >> /tank/storage/d/f1"))
            assert nas.succeed("cat /tank/storage/d/f1") == "one\ntwo\n", "the second writer did not append"
            nas.succeed(run_in("w2", "rm /tank/storage/d/f1"))
            nas.fail("test -e /tank/storage/d/f1")
      '';
  }
)

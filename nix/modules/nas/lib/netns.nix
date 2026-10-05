#? netns setup unit of the nas.apps registry
{ pkgs }:
{
  name,
  ip,
  bridge,
  gateway,
  prefixLength,
  #? a podman root with a uid map has its capabilities in its own userns, but the netns belongs to the initial one
  unprivilegedPorts ? false,
}:
let
  #? Linux interface names (IFNAMSIZ) cannot exceed 15 chars
  shortName = builtins.substring 0 12 name;
  vethPeer = "vb-${shortName}";
  ns = "/run/netns/${name}";
  nsId = ''stat --format=%d:%i "${ns}"'';
  ifindex = "/sys/class/net/${vethPeer}/ifindex";
in
{
  description = "Network namespace for ${name}";
  after = [ "network.target" ];
  path = [ pkgs.iproute2 ] ++ pkgs.lib.optional unprivilegedPorts pkgs.procps;
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
    RuntimeDirectory = "nas-netns-${name}";
  };
  script = ''
    ip netns add "${name}"
    ${nsId} > "$RUNTIME_DIRECTORY/owner"
    ip link add "${vethPeer}" type veth peer name eth0 netns "${name}"

    cp "${ifindex}" "$RUNTIME_DIRECTORY/ifindex"
    ip link set "${vethPeer}" master "${bridge}" up
    ip --netns "${name}" link set lo up
    ip --netns "${name}" address replace "${ip}/${toString prefixLength}" dev eth0
    ip --netns "${name}" link set eth0 up
    ip --netns "${name}" route replace default via "${gateway}" dev eth0
  ''
  + pkgs.lib.optionalString unprivilegedPorts ''
    ip netns exec "${name}" sysctl --quiet --write net.ipv4.ip_unprivileged_port_start=0
  '';
  #? ExecStopPost also runs after a failed start. never delete a host link by name
  postStop = ''
    [[ -s "$RUNTIME_DIRECTORY/owner" && -e "${ns}" ]] || exit 0
    [[ "$(<"$RUNTIME_DIRECTORY/owner")" == "$(${nsId})" ]] || exit 0
    # the kernel can defer veth deletion past the next start if we only drop the namespace
    if [[ -s "$RUNTIME_DIRECTORY/ifindex" && -e "${ifindex}" ]]; then
      [[ "$(<"$RUNTIME_DIRECTORY/ifindex")" == "$(<"${ifindex}")" ]] || exit 0
      ip link delete dev "${vethPeer}"
    fi
    ip netns delete "${name}"
  '';
}

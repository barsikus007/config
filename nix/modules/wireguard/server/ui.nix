{
  lib,
  pkgs,
  config,
  ...
}@args:
let
  clients = config.services.wireguard-server.clientInterfaces;
  names = builtins.attrNames clients;
  inInterface =
    args.inInterface or (
      if builtins.length names == 1 then
        builtins.head names
      else
        throw "wireguard-ui: specify inInterface"
    );
  inInterfacePort = args.inInterfacePort or (clients.${inInterface}.port or 51820);
  inInterfaceAddress = args.inInterfaceAddress or "10.69.228.1";

  #? extra [Interface] lines handed to clients in the web-generated config + QR
  #? set your own awg params here, all keys unset/zero == plain wireguard
  #! the server conf must carry the very same values, otherwise no handshake
  #? amnezia defaults, https://docs.amnezia.org/documentation/instructions/new-amneziawg-selfhosted
  #    Jc = 3               #? junk packet count, raise to 6+ if the handshake gets blocked
  #    Jmin = 10            #? junk packet size range
  #    Jmax = 30
  #    S1 = 15              #? random prefix of the init packet
  #    S2 = 18              #? random prefix of the response packet
  #    S3 = 20              #? random prefix of the cookie reply packet, awg 2.0 only
  #    S4 = 23              #? random prefix of the transport packet, awg 2.0 only
  #    H1 = 1020325451      #? magic header of the init packet, ranges must not overlap
  #    H2 = 3288052141      #? magic header of the response packet
  #    H3 = 1766607858      #? magic header of the underload packet
  #    H4 = 2528465083      #? magic header of the transport packet
  #    I1 = <r 2><b 0x858000010001000000000669636c6f756403636f6d0000010001c00c000100010000105a00044d583737>
  #?   I1-I5 are signature packets (awg 1.5+), the one above mimics a dns answer
  #?   CPS tags: <b 0xHEX> static, <r N> random, <rc N> letters, <rd N> digits, <t> unix time, <c> counter
  #
  #? stun profile, port 3478, keeps 53 free for slipstream
  #! long high-volume udp on 3478 looks like a turn media relay, unlike dns
  #    Jc = 6               #? 4-12 per kernel module readme, Jc/Jmin/Jmax may differ client vs server
  #    Jmin = 20            #? stun/turn messages are 20-200 bytes, junk must match that
  #    Jmax = 200
  #    S1 = 15
  #    S2 = 18
  #    S3 = 20
  #    S4 = 23
  #    H1 = 1020325451
  #    H2 = 3288052141
  #    H3 = 1766607858
  #    H4 = 2528465083
  #    I1 = <b 0x000100002112a442><r 12>
  #    I2 = <b 0x000100002112a442><r 12>
  #?   rfc 5389 binding request: 0001 type, 0000 attr len, 2112a442 cookie, 12b transaction id
  #?   I2 repeats it, real stun clients retransmit after ~500ms when no answer comes
  #! mimicry covers the signature only, tunnel packets stay randomized udp (S* prefix shifts the header)
  #! no reply on port -> active probing sees through it, passive dpi does not
  clientInterfaceExtra = args.clientInterfaceExtra or [ ];
  clientInterfaceExtraFile = pkgs.writeText "wg-client-interface-extra" (
    lib.concatStringsSep "\n" clientInterfaceExtra
  );
  #! patch wireguard-ui so BuildClientConfig appends clientInterfaceExtra to each client [Interface]
  #! upstream has no client-side template, BuildClientConfig is pure string concat
  wireguard-ui-awg = pkgs.wireguard-ui.overrideAttrs (previousAttrs: {
    postPatch = (previousAttrs.postPatch or "") + ''
      substituteInPlace util/util.go \
        --replace-fail 'clientMTU := ""' 'clientMTU := ""
      clientAWG := ""
      if awgFile := os.Getenv("WGUI_CLIENT_INTERFACE_EXTRA_FILE"); awgFile != "" {
        if data, err := os.ReadFile(awgFile); err == nil {
          if extra := strings.TrimRight(string(data), "\n"); extra != "" {
            clientAWG = extra + "\n"
          }
        }
      }' \
        --replace-fail 'clientMTU +' 'clientMTU + clientAWG +'
    '';
  });
in
{
  imports = [
    (import ./. args)
    ../../../modules/services/networking/wireguard-ui.nix
  ];

  services.wireguard-ui = {
    enable = true;
    package = wireguard-ui-awg;
    openFirewall = lib.mkDefault true;
    interface = inInterface;
    environment = {
      # WGUI_PASSWORD_HASH_FILE = "secret";
      # WGUI_ENDPOINT_ADDRESS = "domain.example.net";
      WGUI_SERVER_INTERFACE_ADDRESSES = "${inInterfaceAddress}/24";
      WGUI_SERVER_LISTEN_PORT = toString inInterfacePort;
      #? for pihole-ftl dnsmasq routing
      WGUI_DNS = inInterfaceAddress;
      #? extra [Interface] lines appended to each generated client config (awg params)
      WGUI_CLIENT_INTERFACE_EXTRA_FILE = "${clientInterfaceExtraFile}";
    };
  };
}

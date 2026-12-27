#? options of one traefik route, shared by `nas.edge.routes.<n>` and `nas.apps.<n>.route`
{ lib }:
name:
let
  inherit (lib) mkOption types;
in
{
  options = {
    subdomain = mkOption {
      type = types.str;
      default = name;
      description = "Subdomain under the main host domain";
    };
    portal = mkOption {
      default = null;
      description = "Show this route in the portal when the app is enabled";
      type = types.nullOr (
        types.submodule {
          options = {
            section = mkOption {
              type = types.enum [
                "storage"
                "media"
                "dev"
                "monitoring"
              ];
            };
            order = mkOption {
              type = types.int;
              default = 1000;
            };
            name = mkOption {
              type = types.str;
              default = lib.toSentenceCase name;
            };
            icon = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "Override the automatic selfh.st or Material Design icon by name";
            };
          };
        }
      );
    };
    aliases = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Extra subdomains answered by the same router";
    };
    port = mkOption {
      type = types.nullOr types.port;
      default = null;
      description = "HTTP port on the registry app address (mutually exclusive with target)";
    };
    target = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "URL outside the app registry (mutually exclusive with port)";
    };
    authelia = mkOption {
      type = types.bool;
      default = true;
      description = "Whether to protect the route with Authelia forward-auth";
    };
    lanOnly = mkOption {
      type = types.bool;
      default = false;
      description = "Whether to answer only private client addresses";
    };
    passHostHeader = mkOption {
      type = types.bool;
      default = false;
      description = "Whether to forward the external client Host header to backend";
    };
    transport = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Name of a traefik serversTransport (e.g. long-timeout@file)";
    };
  };
}

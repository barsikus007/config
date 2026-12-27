#? lightweight Organizr-like tabbed iframe portal (0 PHP, 0 SQLite, pure declarative NixOS)
#? icons from https://selfh.st/icons
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nas;
  app = cfg.apps.portal;
  port = 4000;
  prometheus = "prometheus:${toString config.services.prometheus.port}";
  hasPrometheus = cfg.apps.prometheus.enable or false;

  tabs = lib.mapAttrsToList (
    key: route:
    route.portal
    // {
      inherit key;
      inherit (route) url;
    }
  ) (lib.filterAttrs (_: r: r.portal != null) cfg.edge.routes);

  #? these two routers live outside nas.edge.routes
  adminTab = key: order: {
    inherit key order;
    section = "monitoring";
    name = lib.toSentenceCase key;
    url = "https://${key}.${config.networking.fqdn}";
    icon = null;
  };
  groups = lib.groupBy (tab: tab.section) (
    tabs
    ++ [
      (adminTab "traefik" 10)
      (adminTab "router" 50)
    ]
  );
  section =
    key: name:
    lib.optional (groups ? ${key}) {
      inherit name;
      items = lib.sort (a: b: a.order < b.order) groups.${key};
    };
  sections = lib.optionals cfg.edge.enable (
    section "storage" "Storage & Sync"
    ++ section "media" "Media & Downloads"
    ++ section "dev" "Dev & Automation"
    ++ section "monitoring" "Monitoring & Admin"
  );

  iconSet =
    name: version: hash:
    pkgs.fetchurl {
      url = "https://registry.npmjs.org/@iconify-json/${name}/-/${name}-${version}.tgz";
      inherit hash;
    };
  selfhst =
    iconSet "selfhst" "1.2.39"
      "sha512-H8wGOHEEzGGI6E0tEZNNGP+QwzGmXmjeXqPgpz01I7+thqQExT59fe7RQnF7moaqaS5qiFLeiKAekjdUux5Xug==";
  mdi =
    iconSet "mdi" "1.2.3"
      "sha512-O3cLwbDOK7NNDf2ihaQOH5F9JglnulNDFV7WprU2dSoZu3h3cWH//h74uQAB87brHmvFVxIOkuBX2sZSzYhScg==";
  license = pkgs.fetchurl {
    url = "https://www.apache.org/licenses/LICENSE-2.0.txt";
    hash = "sha256-z8d0m5b2O9McPEK1xHG/dWgUBT6EfBDz6wA0F7xSPTA=";
  };

  #? assign stable human-readable IDs to tabs for URL hash routing and iframe management
  portalPkg =
    pkgs.runCommand "nas-portal"
      {
        inherit selfhst mdi;
        tabs = builtins.toJSON sections;
        title = builtins.toJSON cfg.portal.title;
      }
      ''
        mkdir --parents "$out"
        cp ${./portal/index.html} "$out/index.html"
        cp ${license} "$out/LICENSE-2.0.txt"
        ${lib.getExe pkgs.python3} -I - > "$out/config.js" <<'PY'
        import base64
        import json
        import os
        import re
        import tarfile

        def normalize(name):
            return re.sub(r'[^a-z0-9]', "", name.lower())

        def load_icons(source, suffix=""):
            with tarfile.open(os.environ[source]) as archive:
                data = json.load(archive.extractfile("package/icons.json"))
            icons = data["icons"]
            for alias, entry in data.get("aliases", {}).items():
                icons[alias] = icons[entry["parent"]]
            return {
                normalize(key.removesuffix(suffix)): (data, icon)
                for key, icon in icons.items() if key.endswith(suffix)
            }

        icons = load_icons("mdi") | load_icons("selfhst", "-dark")

        def icon_for(tab):
            names = (tab["icon"], tab["key"], tab["name"])
            keys = (normalize(name) for name in names if name)
            data, icon = next((icons[k] for k in keys if k in icons), icons["web"])
            width = icon.get("width", data["width"])
            height = icon.get("height", data["height"])
            svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}">{icon["body"]}</svg>'
            return base64.b64encode(svg.encode()).decode()

        sections = json.loads(os.environ["tabs"])
        ids = {"", "home"}
        for section in sections:
            for tab in section["items"]:
                slug = re.sub(r'[ /_&-]', "", tab["name"].lower())
                tab["id"] = slug if slug not in ids else f'{slug}-{tab["key"]}'
                ids.add(tab["id"])
                tab["icon"] = icon_for(tab)
                del tab["order"], tab["section"]
        print("// monochrome masks from https://github.com/selfhst/icons (https://creativecommons.org/licenses/by/4.0/)")
        print("// Material Design Icons by Pictogrammers (https://github.com/Templarian/MaterialDesign, see LICENSE-2.0.txt)")
        print("window.PORTAL_TITLE = " + os.environ["title"] + ";")
        print("window.PORTAL_SECTIONS = " + json.dumps(sections) + ";")
        PY
      '';
in
{
  config = lib.mkMerge [
    {
      nas.apps.portal = {
        allow = lib.optional hasPrometheus prometheus;
        units = [ "nginx" ];
        user = "nginx";
        #? the nginx module itself allows writable-executable memory (pcre2)
        hardening.jit = true;
        #? route root domain (Host(`${host}`) and Host(`www.${host}`)) to the portal
        route = {
          subdomain = "";
          inherit port;
        };
      };
    }
    (lib.mkIf app.enable {
      #? serve the static portal on the address of the app inside its netns
      services.nginx = {
        enable = true;
        virtualHosts."portal" = {
          listen = [
            {
              addr = app.address;
              inherit port;
              ssl = false;
            }
          ];
          locations."/" = {
            root = portalPkg;
            index = "index.html";
          };
          #? the query is fixed: the portal exposes one metric, not the Prometheus API
          locations."= /status.json" = lib.mkIf hasPrometheus {
            #? the registry fixes the address; prometheus is an /etc/hosts alias, not a DNS record
            proxyPass = "http://${cfg.apps.prometheus.address}:${toString config.services.prometheus.port}/api/v1/query?query=nas_app_down";
            extraConfig = ''
              set $args "";
            '';
          };
        };
      };
    })
  ];
}

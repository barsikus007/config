{
  lib,
  chromium,
  coreutils,
  imagemagick,
  portal,
  runCommand,
  writeShellApplication,
}:
let
  apps = lib.concatMap (section: section.items) (builtins.fromJSON portal.tabs);
  status.data.result = map (app: {
    metric.app = app.key;
    value = [
      0
      "0"
    ];
  }) apps;
  #? config.js runs before the page script
  mocks = /* javascript */ ''
    window.fetch = async () => Response.json(${builtins.toJSON status});
    window.Date = class extends Date {
      constructor() {
        super("2077-04-20T13:37:42");
      }
    };
  '';
  page = runCommand "nas-portal-mocked" { inherit mocks; } ''
    cp --recursive ${portal} "$out"
    chmod --recursive u+w "$out"
    printf '%s' "$mocks" >> "$out/config.js"
  '';
in
writeShellApplication {
  name = "nas-screenshot";
  runtimeInputs = [
    chromium
    coreutils
    imagemagick
  ];
  text = ''
    if [ "$#" -ne 1 ]; then
      echo "usage: nas-screenshot <output-dir>" >&2
      exit 2
    fi

    tmp_dir=$(mktemp --directory --tmpdir nas-screenshot.XXXXXX)
    trap 'rm --recursive --force "$tmp_dir"' EXIT

    #? values of blink::mojom::PreferredColorScheme
    for theme in dark:0 light:1; do
      #? en-GB has a 24-hour clock
      LANGUAGE=en_GB timeout 60 chromium --headless --user-data-dir="$tmp_dir/profile" \
        --lang=en-GB --hide-scrollbars --window-size=1920,1080 \
        --blink-settings=preferredColorScheme="''${theme#*:}" \
        --screenshot="$tmp_dir/''${theme%:*}.png" "file://${page}/index.html"
    done

    mkdir --parents "$1"
    #? same slope as in testbed-screenshot
    divider="1245,0 905,1080"
    magick "$tmp_dir/dark.png" \
      \( "$tmp_dir/light.png" \
      \( -size 1920x1080 xc:black -fill white -draw "polygon $divider 1920,1080 1920,0" \) \
      -alpha off -compose CopyOpacity -composite \) \
      -compose over -composite \
      -fill none -stroke white -strokewidth 6 -draw "line $divider" \
      -quality 90 -define webp:use-sharp-yuv=true "$1/nas.webp"
    echo "saved $1/nas.webp"
  '';
}

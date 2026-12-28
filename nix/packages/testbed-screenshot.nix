{
  coreutils,
  imagemagick,
  vm,
  writeShellApplication,
}:
writeShellApplication {
  name = "testbed-screenshot";
  runtimeInputs = [
    coreutils
    imagemagick
  ];
  text = ''
    if [ "$#" -ne 1 ]; then
      echo "usage: testbed-screenshot <output-dir>" >&2
      exit 2
    fi

    #? nvidia has no virgl support
    RENDER_NODE=
    for node in /sys/class/drm/renderD*; do
      [ "$(basename "$(readlink "$node/device/driver")")" != nvidia ] || continue
      RENDER_NODE=/dev/dri/$(basename "$node")
      break
    done
    if [ -z "$RENDER_NODE" ]; then
      echo "no usable GPU render node found" >&2
      exit 1
    fi

    SHARED_DIR=$(mktemp --directory --tmpdir testbed-screenshot.XXXXXX)
    export RENDER_NODE SHARED_DIR

    #! qemu segfaults in mesa on exit, and dumping its memory takes 90 seconds
    ulimit -c 0
    timeout --kill-after=10 300 ${vm}/bin/run-testbed-vm </dev/null || true

    for name in {desktop,windows}-{dark,light}; do
      if [ ! -s "$SHARED_DIR/$name.png" ]; then
        echo "$name.png was not created, see logs in $SHARED_DIR" >&2
        exit 1
      fi
    done
    mkdir --parents "$1"
    #? x where the divider starts
    top=740
    divider="$top,0 $((top - 340)),1080"
    #? name:left:right
    for shot in desktop:light:dark windows:dark:light; do
      IFS=: read -r name left right <<< "$shot"
      #? webp is 8 times smaller than png, and GitHub renders it
      magick "$SHARED_DIR/$name-$left.png" \
        \( "$SHARED_DIR/$name-$right.png" \
        \( -size 1920x1080 xc:black -fill white -draw "polygon $divider 1920,1080 1920,0" \) \
        -alpha off -compose CopyOpacity -composite \) \
        -compose over -composite \
        -fill none -stroke white -strokewidth 6 -draw "line $divider" \
        -quality 90 -define webp:use-sharp-yuv=true "$1/$name.webp"
    done
    rm --recursive --force "$SHARED_DIR"
    echo "saved $1/desktop.webp and $1/windows.webp"
  '';
}

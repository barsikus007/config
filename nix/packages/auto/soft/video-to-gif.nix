{
  writeShellApplication,
  coreutils,
  ffmpeg-headless,
  libnotify,
}:
#? usage: video-to-gif VIDEO; writes VIDEO's name with .gif next to it (to $TMPDIR if that dir is read-only) and prints the path
writeShellApplication {
  name = "video-to-gif";
  runtimeInputs = [
    coreutils
    ffmpeg-headless
    libnotify
  ];
  text = ''
    src=$1
    base=$(basename "$src")
    name=''${base%.*}.gif
    dir=$(dirname "$src")
    [[ -w $dir ]] || dir=''${TMPDIR:-/tmp}
    out=$dir/$name

    #? a gif newer than its video is an earlier conversion of it
    if [[ ! $out -nt $src ]]; then
      id=$(notify-send --app-name="Video to GIF" --icon=image-x-generic --print-id \
        "Converting to GIF" "$name" 2>/dev/null || true)
      if ! err=$(ffmpeg -nostdin -v error -y -i "$src" -an \
        -vf "fps=15,scale='min(640,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" \
        -f gif "$out.part" 2>&1); then
        rm --force "$out.part"
        notify-send --app-name="Video to GIF" --icon=dialog-error ''${id:+--replace-id="$id"} \
          "GIF conversion failed" "''${err:0:300}" 2>/dev/null || true
        printf '%s\n' "$err" >&2
        exit 1
      fi
      mv --force "$out.part" "$out"
      notify-send --app-name="Video to GIF" --icon=image-x-generic ''${id:+--replace-id="$id"} \
        "GIF ready" "$name" 2>/dev/null || true
    fi
    printf '%s\n' "$out"
  '';
}

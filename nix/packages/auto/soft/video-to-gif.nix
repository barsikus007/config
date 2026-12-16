{
  coreutils,
  ffmpeg-headless,
  libnotify,
  writeShellApplication,
}:
#? usage: video-to-gif [--gif|--telegram] VIDEO; writes .gif or .telegram.mp4 next to VIDEO (to $TMPDIR if that dir is read-only) and prints the path

#? Telegram re-encodes real GIFs on the server. uploads can shrink to 320 px on the long side
# https://core.telegram.org/api/gifs#uploading-gifs
# https://bugs.telegram.org/c/69315
#? check on another device: the sender can still see the local original
# https://github.com/telegramdesktop/tdesktop/issues/28353#issuecomment-2330180740
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/storage/file_upload.cpp#L353-L358
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/data/data_document.cpp#L1699-L1718

#? paste a local file URI and send as a single media item, not a document or album
#? AyuGram sets documentAttributeAnimated for MP4 without an audio track and adds it to saved GIFs
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/history/history_widget.cpp#L8126-L8137
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/storage/storage_media_prepare.cpp#L380-L386
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/storage/localimageloader.cpp#L1063-L1073
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/data/stickers/data_stickers.cpp#L346-L359
#? nosound_video requests video instead of GIF, even without audio. Desktop 7.1.2 had a send-as-GIF bug
# https://core.telegram.org/constructor/inputMediaUploadedDocument
# https://bugs.telegram.org/c/65064
#? AyuGram sends documentAttributeAnimated after documentAttributeVideo, as Web K expects
# https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/api/api_media.cpp#L43-L58
# https://github.com/TelegramOrg/Telegram-web-k/blob/9d427e76a688569596e495ab43873bf05513c45e/src/lib/appManagers/appMessagesManager.ts#L4233-L4240

#? Android has separate GIF autoplay settings but uses video download limits for GIFs
# https://github.com/DrKLO/Telegram/blob/4a0740dc2a41e53bbb563eee9dafdcf3999bb8d7/TMessagesProj/src/main/java/org/telegram/ui/Cells/ChatMessageCell.java#L7810-L7813
# https://github.com/DrKLO/Telegram/blob/4a0740dc2a41e53bbb563eee9dafdcf3999bb8d7/TMessagesProj/src/main/java/org/telegram/messenger/DownloadController.java#L693-L775
#? iOS autoplay still depends on autoplayGif and automatic download or a local copy
# https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/TelegramUI/Components/Chat/ChatMessageMediaBubbleContentNode/Sources/ChatMessageMediaBubbleContentNode.swift#L181-L188
writeShellApplication {
  name = "video-to-gif";
  runtimeInputs = [
    coreutils
    ffmpeg-headless
    libnotify
  ];
  text = ''
    mode=gif
    case ''${1:-} in
      (--gif|--telegram) mode=''${1#--}; shift ;;
    esac
    if [[ $# != 1 || ! -f $1 ]]; then
      printf 'usage: video-to-gif [--gif|--telegram] VIDEO\n' >&2
      exit 2
    fi

    src=$1
    base=$(basename -- "$src")
    dir=$(dirname -- "$src")
    [[ -w $dir ]] || dir=$(mktemp --directory --tmpdir video-to-gif.XXXXXXXX)
    name=''${base%.*}.gif
    if [[ $mode == telegram ]]; then
      name=''${base%.*}.telegram.mp4
    fi
    out=$dir/$name
    [[ ! $out -ef $src ]] || exit 1
    #? a gif newer than its video is an earlier conversion of it
    if [[ -f $out && -s $out && $out -nt $src ]]; then
      printf '%s\n' "$out"
      exit
    fi

    part=$(mktemp --tmpdir="$dir" .video-to-gif.XXXXXXXX)
    trap 'rm --force "$part"' EXIT
    encode() {
      #? let FFmpeg select the main video, the first stream may be a low-res preview
      #? drop all audio tracks, even a silent track prevents AyuGram from selecting GIF mode
      # https://ffmpeg.org/ffmpeg.html#Automatic-stream-selection
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/media/clip/media_clip_ffmpeg.cpp#L333-L336
      ffmpeg -nostdin -loglevel error -abort_on empty_output -y -i "$src" \
        -an -sn -dn -map_metadata -1 -map_chapters -1 "$@" "$part"
    }

    convert() {
      if [[ $mode == gif ]]; then
        #? keep real GIFs for Discord: gifv describes an embed, not an uploaded silent MP4
        # https://docs.discord.com/developers/resources/message#embed-object-embed-types
        #? compare attachment url with proxy_url before blaming compression. no documented 320 px GIF cap
        # https://docs.discord.com/developers/resources/message#attachment-object-attachment-structure
        #? Discord checks size before compression (20 MB free, 50 MB Basic, up to 1 GB Nitro per FAQ)
        # https://support.discord.com/hc/en-us/articles/25444343291031
        #? mobile data saver can lower upload quality, reduced motion disables GIF autoplay
        # https://support.discord.com/hc/en-us/articles/9665451164951
        # https://support.discord.com/hc/en-us/articles/360040613412
        #? 15 fps and 640 px width limit file size, not Discord requirements
        #? favor changing pixels in the palette, limit dithering to the changed rectangle
        # https://ffmpeg.org/ffmpeg-filters.html#palettegen
        # https://ffmpeg.org/ffmpeg-filters.html#paletteuse
        encode -filter:v "fps=15,scale='min(640,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" -f gif
        return
      fi

      #? Desktop rejects previews beyond 20:1, x264 needs even dimensions for yuv420p
      #? pad before scaling so thin strips never round down to zero pixels
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/ui/chat/attach/attach_prepare.cpp#L522-L527
      # https://github.com/mirror/x264/blob/c24e06c2e184345ceb33eb20a15d1024d9fd3497/encoder/encoder.c#L506-L532
      # https://ffmpeg.org/ffmpeg-filters.html#pad
      local pad="pad='2*ceil(max(iw,ih/20)/2)':'2*ceil(max(ih,iw/20)/2)':-1:-1"

      #? Android's isNewGifDocument rejects either side over 1280, also hiding Save to GIFs
      #? fit both axes without upscaling, keep square pixels and even dimensions after scaling
      # https://github.com/DrKLO/Telegram/blob/4a0740dc2a41e53bbb563eee9dafdcf3999bb8d7/TMessagesProj/src/main/java/org/telegram/messenger/MessageObject.java#L7248-L7266
      # https://github.com/DrKLO/Telegram/blob/4a0740dc2a41e53bbb563eee9dafdcf3999bb8d7/TMessagesProj/src/main/java/org/telegram/ui/ChatActivity.java#L47566-L47570
      # https://ffmpeg.org/ffmpeg-filters.html#scale
      local scale="scale='min(1280,iw)':'min(1280,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2:reset_sar=1:flags=lanczos"

      #? Telegram uses silent H.264 in MP4. 30 fps and CRF 18 are local quality choices
      # https://core.telegram.org/api/gifs
      # https://ffmpeg.org/ffmpeg-codecs.html#libx264_002c-libx264rgb
      local video=(-filter:v "fps=30,$pad,$scale" -codec:v libx264 -pix_fmt yuv420p -crf 18 -f mp4)
      #? AyuGram looks for moov in the first 128 KiB to enable streaming
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/media/clip/media_clip_check_streaming.cpp#L22-L73
      # https://ffmpeg.org/ffmpeg-formats.html#MOV_002fMPEG_002d4_002fISOMBFF-muxers
      encode "''${video[@]}" -movflags +faststart || return 1

      #? Web K marks silent MP4 as animated only between 10 KiB and 10 MiB on upload, not playback
      # https://github.com/TelegramOrg/Telegram-web-k/blob/9d427e76a688569596e495ab43873bf05513c45e/src/components/popups/newMedia.tsx#L1601-L1609
      # https://github.com/TelegramOrg/Telegram-web-k/blob/9d427e76a688569596e495ab43873bf05513c45e/src/lib/appManagers/utils/docs/canVideoBeAnimated.ts#L8-L15
      #? AyuGram also checks 10 MiB for animated previews, not for documentAttributeAnimated
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/media/clip/media_clip_ffmpeg.h#L25
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/media/clip/media_clip_ffmpeg.cpp#L400-L411
      # https://github.com/AyuGram/AyuGramDesktop/blob/v7.2.9/Telegram/SourceFiles/ui/chat/attach/attach_single_media_preview.cpp#L41-L46
      local size duration rate
      size=$(stat --format=%s "$part") || return 1
      if (( size <= 10 * 1024 )); then
        #? reserve space for the index before the frames, without adding frames
        # https://ffmpeg.org/ffmpeg-formats.html#Options-8
        encode "''${video[@]}" -moov_size 10240 || return 1
      elif (( size >= 10 * 1024 * 1024 )); then
        duration=$(ffprobe -loglevel error -show_entries format=duration -output_format default=nokey=1:noprint_wrappers=1 "$part") || return 1
        #? retry from source with capped bitrate, -fs would truncate the clip
        # https://ffmpeg.org/ffmpeg.html#Main-options
        #? reserve 1 MiB for MP4 overhead, add 1 s for rounding and 1 s for the VBV buffer
        # https://ffmpeg.org/ffmpeg-codecs.html#Codec-Options
        rate=$((9 * 1024 * 1024 * 8 / (''${duration%.*} + 2)))
        encode "''${video[@]}" -movflags +faststart -maxrate:v "$rate" -bufsize:v "$rate" || return 1
        if (( $(stat --format=%s "$part") >= 10 * 1024 * 1024 )); then
          printf 'animation exceeds 10 MiB, use a shorter clip\n' >&2
          return 1
        fi
      fi
    }

    id=$(notify-send --app-name="Video to GIF" --icon=image-x-generic --print-id \
      "converting to GIF" "$name" 2>/dev/null || true)
    if ! err=$(convert 2>&1); then
      notify-send --app-name="Video to GIF" --icon=dialog-error ''${id:+--replace-id="$id"} \
        "GIF conversion failed" "''${err:0:300}" 2>/dev/null || true
      printf '%s\n' "$err" >&2
      exit 1
    fi
    mv --force --no-target-directory "$part" "$out"
    notify-send --app-name="Video to GIF" --icon=image-x-generic ''${id:+--replace-id="$id"} \
      "GIF ready" "$name" 2>/dev/null || true
    printf '%s\n' "$out"
  '';
}

{
  config,
  lib,
  pkgs,
  ...
}:
#! whisrs dictation, tried alongside hyprwhspr.nix; driven by niri keybind -> `whisrs toggle`
#? https://github.com/y0sif/whisrs
#? local parakeet: native backend is still a stub, no upstream issue tracks it - watch the file;
#? until then only via the python sidecar
#? https://github.com/y0sif/whisrs/blob/main/src/transcription/local_parakeet.rs
#? https://github.com/y0sif/whisrs/tree/main/contrib/asr-sidecars/parakeet
let
  prompt = "Расшифровка технической речи на русском. Сохраняй названия программ и технологий латиницей: GitHub, GitLab, Docker, Kubernetes, kubectl, nginx, systemd, Nix, NixOS, Python, Rust, Wayland, niri.";
  llm_instruction = "Текст - сырая расшифровка русской голосовой диктовки. Отредактируй её.\n\nСтрогие правила:\n1. КАТЕГОРИЧЕСКИ ЗАПРЕЩЕНА ЦЕНЗУРА: сохраняй абсолютно весь русский мат, обсценную лексику, ругательства и сленг ровно так, как сказано. Никаких звёздочек (***), эвфемизмов или удалений.\n2. КАТЕГОРИЧЕСКИ ЗАПРЕЩЕНО СОКРАЩАТЬ: сохраняй все слова, структуру и длину предложений. Не пересказывай, не выбрасывай слова и не делай текст \"лаконичнее\".\n3. Исправляй только пунктуацию, регистр букв, заикания подряд (\"я я пошёл\" -> \"я пошёл\") и явные фонетические ошибки распознавателя.\n4. Названия технологий и софта пиши латиницей (Docker, Kubernetes, GitHub, GitLab, NixOS, niri, Wayland, systemd, Rust, Python и др.).\n5. Выведи ТОЛЬКО итоговый текст без кавычек, пояснений и тегов [Audio 1:].";

  #? asr-sidecar sends the hint as form field `hotwords` (for whisrs' own sidecar servers), but
  #? OpenAI-compatible /audio/transcriptions and whisper-server read only `prompt`;
  #? without it technical terms are recognised noticeably worse
  whisrs = pkgs.whisrs.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/transcription/asr_sidecar.rs \
        --replace-fail 'form.text("hotwords", prompt.clone())' 'form.text("prompt", prompt.clone())'
      #! with an image (or other non-text) on the clipboard -rs gives up pasting and types instead,
      #! and uinput typing ignores the active xkb group: russian comes out as "Lj,fdm..."
      #? paste over it anyway; clipboard_fallback = true skips the restore, so nothing reads `saved`
      #! terminals get Ctrl+Shift+V with no config knob to turn it off
      substituteInPlace src/daemon/injection.rs \
        --replace-fail 'let saved = match clipboard.get_text() {' 'let saved = match clipboard.get_text().or_else(|_| anyhow::Ok(String::new())) {' \
        --replace-fail 'let combo: &[Key] = if is_terminal {' 'let combo: &[Key] = if is_terminal && false {'
    '';
    #? asserts exactly the type-instead-of-paste fallback removed above
    checkFlags = (old.checkFlags or [ ]) ++ [
      "--skip=injection::tests::unreadable_clipboard_typing_copies_only_the_untyped_rest"
    ];
  });

  #! no api_key here, it would land in /nix/store: put the proxy keys by hand into
  #! [asr-sidecar] and [llm] of ~/.config/whisrs/config.toml
  defaultConfig = (pkgs.formats.toml { }).generate "whisrs-config.toml" {
    general = {
      inherit prompt llm_instruction;
      backend = "asr-sidecar";
      language = "ru";
      audio_feedback = true;
      llm_post_process = true;
    };
    asr-sidecar = {
      url = "http://nas.lan:20128/v1/audio/transcriptions";
      model = "groq/whisper-large-v3";
    };
    llm = {
      api_url = "http://nas.lan:20128/v1/chat/completions";
      model = "groq/qwen/qwen3.8-27b";
    };
    #? record through the easyeffects chain
    audio.device = "easyeffects_source";
    input = {
      #! not auto: it picks wayland-vk, which Electron/VS Code ignores
      backend = "uinput";
      #? paste does not depend on the layout and sends Ctrl+Shift+V itself in terminals
      paste = true;
      clipboard_fallback = true;
    };
    hooks.media_auto_pause = true;
  };

  #? whisrs rewrites this file itself (`whisrs config`), so a copy, not a store symlink
  initConfig = pkgs.writeShellScript "whisrs-init-config" ''
    set -o errexit -o nounset -o pipefail

    config_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/whisrs"
    ${pkgs.coreutils}/bin/mkdir --parents "$config_dir"
    config_file="$config_dir/config.toml"
    if [ -e "$config_file" ] || [ -L "$config_file" ]; then exit 0; fi
    umask 077
    set -o noclobber
    ${pkgs.coreutils}/bin/cat ${defaultConfig} > "$config_file"
  '';
in
{
  custom.persist.home.directories = [ ".config/whisrs" ];

  environment.systemPackages = [ whisrs ];

  systemd.user.services.whisrs = {
    description = "whisrs dictation daemon";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    #? `niri msg focused-window` tells terminals (Ctrl+Shift+V) from the rest; the unit PATH has no niri
    path = [ config.programs.niri.package ];
    serviceConfig = {
      ExecStartPre = initConfig;
      ExecStart = lib.getExe' whisrs "whisrsd";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };
}

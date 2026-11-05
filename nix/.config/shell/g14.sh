#!/usr/bin/env bash

#? ROG G14 specific
#? deps: tmux asusctl fzf vicinae yt-dlp
asus_anime_demo_select() {
  # use fzf (default) or vicinae dmenu (--interactive) to pick a subfolder and link its frames.gif / sound.mp3 into ~/.config/rog/
  local ROG_ANIME_DIR=~/.config/rog
  local SELECTED_VIDEO
  SELECTED_VIDEO=$(
    find "$ROG_ANIME_DIR" -mindepth 2 -maxdepth 2 \( -name "frames.gif" -o -name "sound.mp3" \) \
      -printf '%h\n' | sort --unique |
      sed "s|$ROG_ANIME_DIR/||" |
      if [ "${1}" = "--interactive" ]; then
        vicinae dmenu --placeholder "ROG ANIME preset> "
      else
        fzf --prompt="ROG ANIME preset> " --preview="ls $ROG_ANIME_DIR/{}"
      fi
  ) || return 1

  local SELECTED_VIDEO_DIR="$ROG_ANIME_DIR/$SELECTED_VIDEO"
  [ -f "$SELECTED_VIDEO_DIR/frames.gif" ] && ln --symbolic --force "$SELECTED_VIDEO_DIR/frames.gif" "$ROG_ANIME_DIR/frames.gif" && echo "frames -> $SELECTED_VIDEO/frames.gif"
  [ -f "$SELECTED_VIDEO_DIR/sound.mp3" ] && ln --symbolic --force "$SELECTED_VIDEO_DIR/sound.mp3" "$ROG_ANIME_DIR/sound.mp3" && echo "sound  -> $SELECTED_VIDEO/sound.mp3"
}
asus_anime_demo_select_interactive() { asus_anime_demo_select --interactive; }

asus_anime_demo_download() {
  local VIDEO_ID VIDEO_TITLE VIDEO_FOLDER
  if [ -n "$1" ]; then
    VIDEO_ID=$1
  else
    local VIDEO_ID_ENTRY
    VIDEO_ID_ENTRY=$(printf '%s\n' \
      "UkgK8eUdpAo bad-apple" \
      "dQw4w9WgXcQ rickroll" |
      fzf --prompt="Download preset> ") || return 1
    VIDEO_ID=$(echo "$VIDEO_ID_ENTRY" | awk '{print $1}')
  fi

  VIDEO_TITLE=$(yt-dlp --get-filename --output "%(title)s" "$VIDEO_ID" 2>/dev/null | tr ' /' '_-' | tr --complement --delete '[:alnum:]_-')
  VIDEO_FOLDER=~/.config/rog/${VIDEO_ID}__${VIDEO_TITLE}
  mkdir --parents "$VIDEO_FOLDER"
  # TODO: fix timings
  yt-dlp "$VIDEO_ID" --output - | ffmpeg -i - -filter_complex "[0:v]fps=30,scale=66:-1,setpts=0.645*PTS[v]" -map '[v]' -loop 0 "$VIDEO_FOLDER/frames.gif" "$VIDEO_FOLDER/sound.mp3" -y
}

alias asus_anime_clear='asusctl anime --enable-display false > /dev/null'
alias asus_anime_demo_stop_cleanup='asus_anime_clear && asusctl anime --enable-powersave-anim true > /dev/null'
alias asus_anime_demo_stop_gif='tmux kill-session -t anime 2> /dev/null'
alias asus_anime_demo_start_prepare='asus_anime_clear && asusctl anime --enable-powersave-anim false > /dev/null'
alias asus_anime_demo_start_gif='tmux new -s anime -d "asusctl anime gif --path ~/.config/rog/frames.gif"'
alias asus_anime_demo_show_splash='asusctl anime pixel-image --path ~/.config/rog/bad-apple.png'
alias asus_anime_demo_stop_sound='tmux kill-session -t sound 2> /dev/null'
alias asus_anime_demo_stop='asus_anime_demo_stop_sound; asus_anime_demo_stop_gif; asus_anime_demo_stop_cleanup'
alias asus_anime_demo_start_sound='tmux new -s sound -d "while true; do pw-play --target alsa_output.pci-0000_04_00.6.analog-stereo ~/.config/rog/sound.mp3; done"'
#? 0.5s for matrix to start
alias asus_anime_demo_start='asus_anime_demo_stop && asus_anime_demo_start_prepare && asus_anime_demo_start_gif && sleep 0.5 && asus_anime_demo_start_sound'
asus_anime_toggle() {
  #? it could be setted to off for no reason
  asusctl anime --brightness high
  # if grep -q 'display_enabled: true' /etc/asusd/anime.ron; then
  if grep --quiet 'builtin_anims_enabled: true' /etc/asusd/anime.ron; then
    asusctl anime --enable-powersave-anim false
    # asusctl anime --enable-display false
  else
    asusctl anime --enable-powersave-anim true
    # asusctl anime --enable-display true
  fi
}
asus_anime_demo_toggle() {
  # demo toggle function (for dedicated key)
  (
    DEMO_FILE=/tmp/asus-is-demo-working
    if [ -f "$DEMO_FILE" ]; then
      asus_anime_demo_stop && rm "$DEMO_FILE"
    else
      asus_anime_demo_start && touch "$DEMO_FILE"
    fi
  )
}

#? asusctl specific
asus_fans_monitor() {
  watch --interval 1 "for f in /sys/class/hwmon/hwmon*/fan*_input; do echo \"\$(< \${f%_input}_label): \$(< \$f) RPM\"; done"
}
asus_fans_reset() {
  sudo cp --force /etc/static/asusd/fan_curves.ron /etc/asusd/fan_curves.ron && sudo systemctl restart asusd.service
}
#! force stop fans (https://github.com/cronosun/atrofac/blob/master/ADVANCED.md#limits)
asus_fans_stop_cpu() {
  (
    p=$(asusctl profile get | awk '/Active profile/ {print $3}')
    asusctl fan-curve --mod-profile "$p" --fan cpu --data "39c:0%,49c:0%,59c:0%,69c:0%,79c:31%,89c:49%,99c:56%,100c:56%"
    asusctl fan-curve --mod-profile "$p" --enable-fan-curves true
  )
}
asus_fans_stop_gpu() {
  (
    p=$(asusctl profile get | awk '/Active profile/ {print $3}')
    asusctl fan-curve --mod-profile "$p" --fan gpu --data "39c:0%,49c:0%,59c:0%,69c:0%,79c:34%,89c:51%,99c:61%,100c:61%"
    asusctl fan-curve --mod-profile "$p" --enable-fan-curves true
  )
}
asus_fans_stop() {
  asus_fans_stop_cpu && asus_fans_stop_gpu
}
asus_fans_airplane() {
  (
    p=$(asusctl profile get | awk '/Active profile/ {print $3}')
    asusctl fan-curve --mod-profile "$p" --fan cpu --data "20c:100%,44c:100%,47c:100%,50c:100%,53c:100%,56c:100%,60c:100%,98c:100%"
    asusctl fan-curve --mod-profile "$p" --fan gpu --data "20c:100%,44c:100%,47c:100%,50c:100%,53c:100%,56c:100%,60c:100%,98c:100%"
    asusctl fan-curve --mod-profile "$p" --enable-fan-curves true
  )
}

#? laptop specific
dgpu_check_processes() {
  #? cardwire (Smart) hides the dGPU nodes and sysfs from everything not allowed
  local -x CARDWIRE_ALLOW=1
  fuser --verbose /dev/nvidia*
  cat /sys/bus/pci/devices/0000:0{1,4}:00.0/power{_state,/runtime_status}
}
dgpu_switch_to_integrated/vfio() {
  dgpu_check_processes
  #? both keep /dev/nvidia0 open (cardwired via its EGL/Vulkan probe), so nvidia cannot be unloaded;
  #? with cardwired stopped nothing is hidden from lsof below either; dgpu-hybrid starts it again
  sudo systemctl stop cardwired.service lactd.service
  sudo chmod 000 /dev/nvidia* 2>/dev/null || true
  #? util-linux/bin/kill
  lsof -t /dev/nvidia* 2>/dev/null | sort --unique | sudo xargs --no-run-if-empty \
    /run/current-system/sw/bin/kill --verbose --signal QUIT \
    --timeout 1000 TERM \
    --timeout 1000 KILL \
    --timeout 1000 0
  sudo modprobe --remove --all nvidia{_drm,_uvm,_modeset,} && sudo modprobe vfio-pci
  sudo chmod 666 /dev/nvidia* 2>/dev/null || true
  sudo systemctl start lactd.service
  dgpu_check_processes
}
dgpu_switch_to_hybrid() {
  dgpu_check_processes
  systemctl start dgpu-hybrid.service
  dgpu_check_processes
}

boost() {
  # https://www.reddit.com/r/linuxmint/comments/12n8qfe/comment/jge3kys/
  if grep --quiet 0 /sys/devices/system/cpu/cpufreq/boost; then
    echo "1" | sudo tee /sys/devices/system/cpu/cpufreq/boost
    echo "CPU boost enabled"
  else
    echo "0" | sudo tee /sys/devices/system/cpu/cpufreq/boost
    echo "CPU boost disabled"
  fi
}

battery() {
  awk '{print $1*10^-6 " W"}' /sys/class/power_supply/BAT0/power_now
}

power_draw() {
  watch --interval=5 --exec zsh -c battery
}

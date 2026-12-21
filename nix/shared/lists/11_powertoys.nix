{ pkgs }:
#? https://learn.microsoft.com/en-us/windows/powertoys/ analogs
with pkgs;
[
  # `systemd-inhibit` cat/`systemd-inhibit --what=idle:sleep --why="keep awake" sleep infinity` # ? Awake
  # `noctalia msg color-pick`/`hyprpicker --autocopy --notify` # ? Color Picker
  # ? File Locksmith
  lsof
  psmisc # (fuser)
  xnconvert # ? Image Resizer
  krename # ? PowerRename
  # https://github.com/Genymobile/screen-ruler # ? Screen Ruler
  # ocr-screen-region # ? Text Extractor

  #? https://noctalia.dev/plugins/community/screen-toolkit
  tesseract
  # (tesseract.override {
  #   enableLanguages = [
  #     "eng"
  #     "rus"
  #   ];
  # })
  bc
  zbar
  wl-screenrec
  translate-shell
]

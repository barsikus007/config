# [Quest 2](./README.md)

- 5408x2736 - native resolution for Quest 2 PCVR (140% in WiVRn)
  - only HEVC is HW accelerated for 8K
  - to play YT videos or open links
    - `adb shell am start -a android.intent.action.VIEW -d <url>`
    - `adb shell am start -p com.igalia.wolvic.metastore -a android.intent.action.VIEW -d <url>`
    - `adb shell am start -p com.google.android.apps.youtube.vr.oculus -a android.intent.action.VIEW -d <url>`

## software

- [WiVRn](https://www.meta.com/experiences/7959676140827574)
  - `VERSION=$(wivrn-server --version) && VERSION=${VERSION#'WiVRn version '}; curl --fail --silent --show-error --location --output /tmp/wivrn.apk "https://github.com/WiVRn/WiVRn/releases/download/v$VERSION/WiVRn-release.apk" && adb install -r /tmp/wivrn.apk && rm --force /tmp/wivrn.apk`
- SteamVR.apk
  - `adb -d install "$HOME/.local/share/Steam/steamapps/common/SteamVR/drivers/vrlink/resources/android-steamlinkvr-release.apk"`
- [cast](https://horizon.meta.com/casting/)
  - `scrcpy --crop=1832:1920:1832:0 --max-fps=60 --video-bit-rate=24M --audio-source=playback`
    - half of 3664x1920
- standalone
  - [piracy](https://github.com/skrimix/yaas/releases/download/nightly/YAAS-linux-x86_64.AppImage)
  - [SideQuest](https://sidequestvr.com/setup-howto)
  - [OVR Metrics Tool](https://www.meta.com/experiences/2372625889463779)
  - [browser](https://www.meta.com/experiences/5917120145021341)
  - [player (paid)](https://www.meta.com/experiences/5936567899722707)
- [obtanium list](./obtanium/quest.txt) - `adb push docs/android/obtanium/quest.txt /sdcard/Download/apps.txt`
  - `curl --fail --silent --show-error --location --output /tmp/obtainium.apk https://github.com/ImranR98/Obtainium/releases/latest/download/app-arm64-v8a-release.apk && adb install -r /tmp/obtainium.apk && rm --force /tmp/obtainium.apk`
  - [root solution](https://github.com/Lumince/singularity)
    - [firmware source](https://cocaine.trade/Quest_2_firmware)
    - `adb reboot sideload && adb -d sideload q2_52371960014100150.zip`

## games

- PC
  - [Half-Life: Alyx](https://store.steampowered.com/app/546560/HalfLife_Alyx/)
  - [VRChat](https://store.steampowered.com/app/438100/VRChat/)
  - [Beat Saber](https://store.steampowered.com/app/620980/Beat_Saber/)
  - [? BONEWORKS](https://store.steampowered.com/app/823500/BONEWORKS/)
  - [? Among Us VR](https://store.steampowered.com/app/1849900/Among_Us_VR/)
  - [? LOW-FI](https://store.steampowered.com/app/395830/LOWFI/)
  - [? The Utility Room](https://store.steampowered.com/app/2091960/The_Utility_Room/)
  - [? Spice and Wolf VR](https://rutracker.org/forum/viewtopic.php?t=6824037)
- standalone
  - [Beat Saber](https://www.meta.com/experiences/2448060205267927)
    - [MBF](https://bsmg.wiki/quest/modding-with-mbf.html)
      - [install](https://lauriethefish.github.io/ModsBeforeFriday/) via chromium
      - [backup](https://bsmg.wiki/quest-modding.html#backup-save-data-using-sidequest)
        - `mkdir --parents /tank/storage/games/VR/backups && adb pull -a /sdcard/Android/data/com.beatgames.beatsaber/ /sdcard/ModData/ /tank/storage/games/VR/backups/`
      - [mods](https://mods.bsquest.xyz/qavs/?)
  - [The Room VR: A Dark Matter](https://www.meta.com/experiences/2124523024270629)
  - [? Waltz of the Wizard](https://www.meta.com/experiences/2280285932034855)

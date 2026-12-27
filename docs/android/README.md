# [Android](../README.md)

## devices

### [Quest 2](./quest.md)

### OnePlus 15

- [recovery](https://orangefox.download/device/69b830b992ddd30a0d733660)
- fixes
  - `https://github.com/fankes/ColorOSNotifyIcon`
    - colorless icons
  - `https://github.com/DHD2280/Oxygen-Customizer`
    - weather on AOD
    - force kill in recents

## instructions

### [YouTube Morphe](./morphe.md)

### [Termux](./termux.md)

### [root](./root.md)

#### [install certificates](./certs.md)

### backup apps list

`adb shell` script:

```shell
folder="/sdcard/Documents/Sync/android/app_lists/`date +%Y-%m-%d`"
mkdir --parents $folder
for i in null com.google.android.packageinstaller com.android.vending dev.imranr.obtainium com.looker.droidify com.android.shell; do
  pm list packages -i -3 | grep installer=$i | cut -d':' -f2 | awk '{printf "%s\n", $1}' > $folder/$i.txt
done
```

- show other
  - `pm list packages -i -3 | grep -vE 'installer=(null|com.google.android.packageinstaller|com.android.vending|dev.imranr.obtainium|com.looker.droidify|com.android.shell)'`

### Opera autofill with KeePassDX

1. turn off password, address and card saving in Opera
2. run in `adb shell` as root

   ```shell
   list="$(device_config get autofill compat_mode_allowed_packages)"
   device_config override autofill compat_mode_allowed_packages "$(echo "$list" | sed 's/com\.opera\.browser\[[^]]*\]://')"
   service="$(settings get secure autofill_service)"
   settings put secure autofill_service null
   sleep 2
   settings put secure autofill_service "$service"
   ```

3. restart Opera

- suggestions randomly disappear -> Opera sends each field twice, natively and through compatibility mode -> the script removes it from the compatibility list
  - [KeePassDX#2881](https://github.com/Kunzisoft/KeePassDX/issues/2881)
- the override freezes the whole list, Google can't update it
- repeat after a factory reset
- undo with `device_config clear_override autofill compat_mode_allowed_packages`, then run the last four lines and restart Opera

### persist WiFi ADB

- shizuku
  - phone variants
    - [1](https://www.reddit.com/r/tasker/comments/1j7n1em/project_silently_start_adb_on_boot_without_root/?utm_medium=web3x&utm_term=1)
    - [2](https://www.reddit.com/r/tasker/comments/re8k68/howto_enable_adb_wifi_after_reboot_using_ladb_app/)
    - [3](https://www.reddit.com/r/tasker/comments/rceljk/enable_adb_wifi_on_device_boot_android_11/)
  - PC
    - `IP=10.14.88.15`
    - `adb connect $IP:$(nmap $IP -p 33000-46000 | awk "/\/tcp/" | cut --delimiter=/ --fields=1)`
      - [credits](https://stackoverflow.com/a/70878705)
- root
  - phone
    - enable `setprop persist.adb.tcp.port 5555 && stop adbd && start adbd`
    - disable `resetprop -d persist.adb.tcp.port && stop adbd && start adbd`
  - PC `adb connect 10.14.88.15:5555`

### faster adb file transfer, probably

- [when adb is used for large files transfer](https://developer.android.com/tools/adb#burstMode)
  - `adb kill-server; ADB_BURST_MODE=1 adb start-server`

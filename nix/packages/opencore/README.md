# OpenCore EFI for ROG14 (GA401IV)

EFI for macOS Sonoma, settings live in [default.nix](./default.nix)

## macOS version

| macOS      | SMBIOS           | Wi-Fi            | state                                  |
| ---------- | ---------------- | ---------------- | -------------------------------------- |
| Sonoma 14  | `MacBookPro16,3` | AirportItlwm     | installed and boots                    |
| Sequoia 15 | `MacBookPro16,3` | itlwm + HeliPort | last version for this SMBIOS           |
| Tahoe 26   | `MacBookPro16,2` | itlwm + HeliPort | last version for Intel, so for AMD too |

AMD patches cover all three, start with Sonoma and upgrade once graphics and Wi-Fi work

## create a partition

macOS needs its own partition, about 50G at least, 150G is comfortable

1. find the gap between partitions, `START` is in sectors

   ```shell
   sgdisk="$(nix build 'nixpkgs#gptfdisk^out' --no-link --print-out-paths)/bin/sgdisk"
   sudo "$sgdisk" --print /dev/nvme0n1
   lsblk -o NAME,START,SIZE,PARTLABEL /dev/nvme0n1
   ```

2. back up the partition table and create the partition

   ```shell
   sudo "$sgdisk" --backup="$HOME/nvme-gpt.bak" /dev/nvme0n1 &&
     sudo "$sgdisk" --new=5:<start-sector>:<end-sector> --typecode=5:af0a --change-name=5:macOS /dev/nvme0n1 &&
     sudo partx --add --nr 5 /dev/nvme0n1
   ```

   - `3234852864:3549425663` takes 150G right before Windows and leaves 138G after ZFS for pool growth
   - `0:0` takes the whole largest gap

3. copy `~/nvme-gpt.bak` to another disk
4. in the installer, erase only this partition as APFS in Disk Utility
   - erasing the whole disk destroys NixOS, ZFS and Windows

## prepare a USB drive

- set in BIOS: Secure Boot off, Fast Boot off
- leave Above 4G Decoding off while `npci=0x2000` is in boot-args
  - macOS PCI setup conflicts when both are on

1. find the USB drive partition with `lsblk`
2. format it, this erases the partition

   ```shell
   sudo mkfs.vfat -F 32 -n OPENCORE /dev/<usb-partition>
   udisksctl mount --block-device /dev/<usb-partition>
   ```

3. copy the EFI

   ```shell
   cp --recursive --no-preserve=mode "$(nix build ./nix#opencore --no-link --print-out-paths)/EFI/" /run/media/$USER/OPENCORE/
   ```

4. download Sonoma recovery from Apple

   ```shell
   python3 "$(nix build ./nix#opencore.opencore --no-link --print-out-paths)/Utilities/macrecovery/macrecovery.py" --board-id Mac-827FAC58A8FDFA22 --mlb 00000000000000000 --outdir /run/media/$USER/OPENCORE/com.apple.recovery.boot/ download
   ```

   - `--board-id` is a Mac model, Apple sends the last macOS for it, this one is MacBookAir8,1 and ends at Sonoma
   - ids for other versions are in `Utilities/macrecovery/recovery_urls.txt` of the same OpenCore package

5. unmount with `udisksctl unmount --block-device /dev/<usb-partition>`
6. boot from USB holding Esc to get the OpenCore menu, run `Reset NVRAM` once, boot from USB again the same way and pick the recovery entry
   - `ShowPicker` is off, without Esc OpenCore boots the default entry

to update the EFI, delete `EFI/` on the USB drive and repeat step 3

## boot without USB

[opencore.nix](../../hosts/ROG14/opencore.nix) copies `EFI/OC/` to the NixOS EFI partition and adds `macOS` to systemd-boot

- hold Esc to get the OpenCore menu, Ctrl+Enter there changes the default entry

## debug

- uncomment the DEBUG build, `Misc.Debug`, verbose `boot-args` and `csr-active-config` in [default.nix](./default.nix)
  - OpenCore writes `opencore-*.txt` to the root of the boot partition on every boot
  - a kernel panic stays on the screen
- `Failed to get FSBFrequency data using Apple Platform Info` is expected on a non-Apple machine

### pitfalls

- stuck at `[EB|#LOG:EXITBS:START]` -> kernel did not start, AMD patches do not cover its version or booter quirks are wrong -> check `MaxKernel` of the patches, then `Booter.Quirks`
- stuck after `Successfully initialized AHCI controller` -> CPU core timers are out of sync -> keep AmdTscSync, boot with `cpus=1` to confirm
- `EXITBS` hang with matching patches -> firmware may reject the current quirks -> try the Dortania set: disable `DevirtualiseMmio` and `EnableWriteUnprotector`
- no Wi-Fi in the installer -> `IO80211Family` is not loaded -> set `SecureBootModel` to `Default`
- Bluetooth finds nothing and bluetoothd crashes every 22 s -> BlueToolFixup 2.7.0+ needs two NVRAM variables -> keep both `bluetooth*` entries in `NVRAM.Add`
- old boot-args stay after an EFI change -> NVRAM keeps the previous value -> list the variable in `NVRAM.Delete`

## after install

### serials for Apple ID

[opencore.nix](../../hosts/ROG14/opencore.nix) takes them from sops when it copies the EFI, without them the placeholders stay

- set them before the first Apple ID login
- the USB drive EFI always has placeholders

1. generate them right into sops

   ```shell
   nix run ./nix#opencore.generateSerials
   ```

   - existing serials are never overwritten

2. rebuild the system

## install from local files

recovery only starts the installer: macOS itself, about 14G, is downloaded from Apple on every install
keep the full installer on disk and give it to recovery with [UnPlugged](https://github.com/corpnewt/UnPlugged)

- not tested on this laptop yet

### get the files

1. download both tools

   ```shell
   mkdir --parents ~/Downloads/macOS/ && cd ~/Downloads/macOS/
   git clone https://github.com/corpnewt/gibMacOS
   git clone https://github.com/corpnewt/UnPlugged
   ```

2. open the list of installers, [gibMacOS](https://github.com/corpnewt/gibMacOS) reads it from the Apple update catalog

   ```shell
   python3 gibMacOS/gibMacOS.py --download-dir ~/Downloads/macOS/installer/
   ```

3. type the number of the newest `macOS Sonoma 14.x`, it downloads about 14G from Apple
   - the major version must match recovery
   - `Failed: None` at the end means everything is downloaded
   - if the download breaks, run it again and pick the same version, it resumes
   - delete `installer/` before downloading another version
   - to see the links without downloading, type `I` before the number

### put the files on a USB drive

FAT32 cannot hold a file over 4G, so the installer needs a second partition with exFAT

1. find the USB drive with `lsblk` and unmount its partitions
2. partition and format it, **this erases the whole USB drive**

   ```shell
   printf 'label: dos\n,2G,c\n,,7\n' | sudo sfdisk --wipe=always --wipe-partitions=always /dev/<usb-disk>
   sudo mkfs.vfat -F 32 -n OPENCORE /dev/<usb-disk>1
   sudo "$(nix build 'nixpkgs#exfatprogs^out' --no-link --print-out-paths)/bin/mkfs.exfat" --volume-label=UnPlugged /dev/<usb-disk>2
   ```

3. mount both partitions and copy the installer

   ```shell
   udisksctl mount --block-device /dev/<usb-disk>1
   udisksctl mount --block-device /dev/<usb-disk>2
   cp ~/Downloads/macOS/{installer/InstallAssistant.pkg,UnPlugged/UnPlugged.command} /run/media/$USER/UnPlugged/
   ```

4. `cd ~/config` and add the EFI and recovery, steps 3 and 4 of [prepare a USB drive](#prepare-a-usb-drive)
5. unmount both partitions, this waits until all data is written

   ```shell
   udisksctl unmount --block-device /dev/<usb-disk>1
   udisksctl unmount --block-device /dev/<usb-disk>2
   ```

### run the installer

1. boot from USB holding Esc and pick the recovery entry, it has `(dmg)` in its name
2. in Disk Utility, erase only the macOS partition as APFS with the name `macOS`, then quit Disk Utility
3. open Utilities > Terminal in the top menu bar or press Shift+Win+T, then find the exFAT partition
   - only the first window with four items has this menu, do not open `Reinstall macOS Sonoma`

   ```shell
   diskutil list physical
   ```

4. mount it and start the script, Sonoma recovery does not mount exFAT itself

   ```shell
   mkdir /Volumes/UnPlugged
   /sbin/mount_exfat /dev/<exfat-partition> /Volumes/UnPlugged
   cd /Volumes/UnPlugged
   bash UnPlugged.command
   ```

5. answer the questions: `Fully expand InstallAssistant.pkg`, volume `macOS`, `Copy`, `y`
   - if `Fully expand` is missing or fails, choose `the locally discovered Install macOS Sonoma.app`
6. wait for the installer window and continue as usual, Wi-Fi is not needed
   - keep Terminal open, closing it closes the installer
7. after every reboot, boot from USB holding Esc and pick `macOS Installer`, when it disappears pick `macOS`

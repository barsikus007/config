{
  fetchFromGitHub,
  fetchzip,
  python3,
  runCommand,
  sops,
  util-linux,
  writeShellApplication,
  writeText,
}:
#? EFI for macOS Sonoma on ROG14 (GA401IV)
#? alternatives:
# https://github.com/null2264/umizatou
let
  version = "1.0.8";
  #? DEBUG can write opencore-*.txt next to EFI, see Misc.Debug
  opencore = fetchzip {
    hash = "sha256-9vAO8SrJNofScQ3XjTe4oH3eMcwKx7viavsNjSJB2Iw=";
    # hash = "sha256-8EP8jmw0M/XPBJW54ZZad55Mb8XTd2W/uoUyn9kLaYU=";
    stripRoot = false;
    url = "https://github.com/acidanthera/OpenCorePkg/releases/download/${version}/OpenCore-${version}-RELEASE.zip";
    # url = "https://github.com/acidanthera/OpenCorePkg/releases/download/${version}/OpenCore-${version}-DEBUG.zip";
  };
  lilu = fetchzip {
    hash = "sha256-kvaEFOK6oNRjl6HCmMMKG+25CiN3HB+farNpHRUhYqU=";
    stripRoot = false;
    url = "https://github.com/acidanthera/Lilu/releases/download/1.7.2/Lilu-1.7.2-RELEASE.zip";
  };
  nootedRed = fetchzip {
    hash = "sha256-Ijx/6sCL2rAL0cYXuGaqMZFYVfWf3pKghcaZr9GLBGA=";
    stripRoot = false;
    url = "https://github.com/ChefKissInc/NootedRed/releases/download/v0.8.10/NootedRed-0.8.10-RELEASE.zip";
  };
  virtualSmc = fetchzip {
    hash = "sha256-kU6otLNeJGczGRmvtoTvsk3+FUJM2S5brYsEWG2IpIo=";
    stripRoot = false;
    url = "https://github.com/acidanthera/VirtualSMC/releases/download/1.3.8/VirtualSMC-1.3.8-RELEASE.zip";
  };
  usbToolBox = fetchzip {
    hash = "sha256-74sAxrB1DMGO1V9mWJ80RdVsrhL8Tzf1LKCH+vKj2qU=";
    stripRoot = false;
    url = "https://github.com/USBToolBox/kext/releases/download/1.2.0/USBToolBox-1.2.0-RELEASE.zip";
  };
  airportItlwm = fetchzip {
    hash = "sha256-n4kxR5lmy1T3q264jtDnkjR/blxhMGnGOX9wyoXxCJs=";
    stripRoot = false;
    url = "https://github.com/OpenIntelWireless/itlwm/releases/download/v2.3.0/AirportItlwm_v2.3.0_stable_Sonoma14.4.kext.zip";
  };
  #! CpuTscSync writes MSR_IA32_TSC_ADJUST, which this CPU lacks
  amdTscSync = fetchzip {
    hash = "sha256-EaMiTwaSK/Ee1DMVSDE+i28MfwgeJy7rpjqvZJIUl/Y=";
    stripRoot = false;
    url = "https://github.com/naveenkrdy/AmdTscSync/releases/download/2.0.0/AmdTscSync-2.0.0-RELEASE.zip";
  };
  voodooI2c = fetchzip {
    hash = "sha256-2entowszc5IdxYZwTk54GiZH/V/YA7UdzXtZeUVGgro=";
    stripRoot = false;
    url = "https://github.com/VoodooI2C/VoodooI2C/releases/download/v2.9.1/VoodooI2C-2.9.1-RELEASE.zip";
  };
  appleAlc = fetchzip {
    hash = "sha256-Rdv57PEYeStk9qUBSIcpjvpllzaGH8Tw3UHaMefRNl0=";
    stripRoot = false;
    url = "https://github.com/acidanthera/AppleALC/releases/download/1.9.8/AppleALC-1.9.8-RELEASE.zip";
  };
  ecEnabler = fetchzip {
    hash = "sha256-4J14rlT44ANtWOypkhrT6Q3bDnppcRNL3dFZ2fpKn78=";
    stripRoot = false;
    url = "https://github.com/averycblack/ECEnabler/releases/download/1.0.6/ECEnabler-1.0.6-RELEASE.zip";
  };
  brightnessKeys = fetchzip {
    hash = "sha256-2w4PzzEpmYakemiOyPdVqqXSBqgpkAzUtUVF81Qp0HI=";
    stripRoot = false;
    url = "https://github.com/acidanthera/BrightnessKeys/releases/download/1.0.3/BrightnessKeys-1.0.3-RELEASE.zip";
  };
  intelBluetooth = fetchzip {
    hash = "sha256-2Ypoaa/BvEnWxUdR6rrqsKyZKQTH++ZGaXfMlUd75oM=";
    stripRoot = false;
    url = "https://github.com/OpenIntelWireless/IntelBluetoothFirmware/releases/download/v2.4.0/IntelBluetooth-v2.4.0.zip";
  };
  brcmPatchRam = fetchzip {
    hash = "sha256-/Ehi/cK+IFU9J+EGAhu3G4s6kTr+uQH4lRKWvH5GGkY=";
    stripRoot = false;
    url = "https://github.com/acidanthera/BrcmPatchRAM/releases/download/2.7.2/BrcmPatchRAM-2.7.2-RELEASE.zip";
  };
  amdVanilla = fetchFromGitHub {
    hash = "sha256-Eltypq0GWisbjdEbAsqDIdRSC+BTturmJHKTlM6ojz0=";
    owner = "AMD-OSX";
    repo = "AMD_Vanilla";
    rev = "eaf52ef292abf4ebec899df6d48626569ba50cc6";
  };
  #? ACPI tables with their renames and the USB port map for this chassis
  donor =
    fetchFromGitHub {
      hash = "sha256-o5QhdGrnCQcGKwCZTyP9RLhsnyHPYh9B1QVDvw5v3Cw=";
      owner = "PIut02";
      repo = "ROG-Zephyrus-G14-GA401-Hackintosh";
      rev = "37edc25633ca0ff082c356339ca70f394d363436";
    }
    + "/2020/EFI/OC";

  enable = map (Path: {
    inherit Path;
    Enabled = true;
  });

  #? merged over Docs/Sample.plist, data fields are hex strings
  settings = {
    ACPI.Add = enable [
      "SSDT-EC.aml"
      "SSDT-HPET.aml"
      "SSDT-PLUG-ALT.aml"
      "SSDT-USBX.aml"
      "SSDT-XOSI.aml"
      "SSDT-NoHybGfx.aml"
      "SSDT-USB-Reset.aml"
      #? brightness
      "SSDT-ALS0.aml"
      "SSDT-PNLF.aml"
    ];

    #? same set got past EXITBS on this laptop, both GA401 EFIs use it
    # https://github.com/luisdevelop23/EFI_Asus_Rog_Zhepyruz_G14_GA401
    Booter = {
      MmioWhitelist =
        map
          (Address: {
            inherit Address;
            Enabled = true;
          })
          [
            3758096384 # 0xe0000000
            4244635648 # 0xfd000000
            4276092928 # 0xfee00000
            4276097024 # 0xfee01000
          ];
      Quirks = {
        DevirtualiseMmio = true;
        EnableWriteUnprotector = true;
        RebuildAppleMemoryMap = true;
        SetupVirtualMap = true;
        SyncRuntimePermissions = true;
      };
    };

    #? layout made for this laptop
    # https://github.com/acidanthera/AppleALC/tree/master/Resources/ALC289
    DeviceProperties.Add."PciRoot(0x0)/Pci(0x8,0x1)/Pci(0x0,0x6)" = {
      alctcsel = 1;
      layout-id = 33;
    };

    Kernel = {
      Emulate.DummyPowerManagement = true;
      Quirks = {
        CustomSMBIOSGuid = true;
        DisableRtcChecksum = true;
        PanicNoKextDump = true;
        PowerTimeoutKernelPanic = true;
        ProvideCurrentCpuInfo = true;
      };
    };

    Misc = {
      Boot = {
        HideAuxiliary = false;
        PollAppleHotKeys = true;
        #? boots the default entry at once, hold Esc for the menu
        ShowPicker = false;
        Timeout = 0;
      };
      # Debug = {
      #   AppleDebug = true;
      #   ApplePanic = true;
      #   DisableWatchDog = true;
      #   Target = 67; # 3 stops writing opencore-*.txt
      # };
      Security = {
        AllowSetDefault = true;
        ScanPolicy = 0;
        SecureBootModel = "Disabled";
        Vault = "Optional";
      };
    };

    NVRAM =
      let
        apple = "7C436110-AB2A-4BBB-A880-FE41995C9F82";
      in
      {
        Add.${apple} = {
          #! BlueToolFixup needs both since 2.7.0, bluetoothd crashes in a loop without them
          # https://github.com/acidanthera/BrcmPatchRAM#bluetoolfixup
          bluetoothExternalDongleFailed.data = "00";
          bluetoothInternalControllerInfo.data = "0000000000000000000000000000";
          #! add -alcoff if macOS reboots during boot, it disables AppleALC
          #! npci conflicts with Above 4G Decoding, remove it if that gets enabled in UMAF
          boot-args = "npci=0x2000";
          #? debug needs csr-active-config with 0x8, otherwise a panic reboots at once
          # boot-args = "-v keepsyms=1 debug=0x100 npci=0x2000";
          # csr-active-config = "08000000";
          "prev-lang:kbd" = "656e2d55533a30"; # en-US:0
        };
        #? without Delete an old value in NVRAM wins over Add
        Delete.${apple} = [
          "bluetoothExternalDongleFailed"
          "bluetoothInternalControllerInfo"
          "boot-args"
          "csr-active-config"
          "prev-lang:kbd"
        ];
      };

    #! serials are Sample.plist placeholders, never commit real ones here
    PlatformInfo = {
      Generic.SystemProductName = "MacBookPro16,3";
      UpdateSMBIOSMode = "Custom";
    };

    UEFI.Drivers =
      enable [
        "OpenRuntime.efi"
        "OpenHfsPlus.efi"
      ]
      ++ [
        {
          Arguments = "--preserve-boot";
          Enabled = true;
          Path = "ResetNvramEntry.efi";
        }
      ];
  };

  #? puts random serials for Apple ID into sops, prints nothing secret
  generateSerials = writeShellApplication {
    name = "opencore-generate-serials";
    runtimeInputs = [
      sops
      util-linux
    ];
    text = ''
      secrets=nix/secrets/secrets.yaml
      key="[\"hosts\"][\"$HOSTNAME\"][\"opencore\"]"
      if sops decrypt --extract "$key" "$secrets" > /dev/null 2>&1; then
        echo "serials are already in $secrets, macOS with new ones is a new Mac for Apple" >&2
        exit 1
      fi
      IFS=' |' read -r serial mlb < <(${opencore}/Utilities/macserial/macserial.linux --model ${settings.PlatformInfo.Generic.SystemProductName} --num 1 2> /dev/null)
      uuid=$(uuidgen)
      rom=$(< /sys/class/net/wlp2s0/address)
      printf '{"MLB":"%s","ROM":"%s","SystemSerialNumber":"%s","SystemUUID":"%s"}' "$mlb" "$rom" "$serial" "''${uuid^^}" |
        sops set --value-stdin "$secrets" "$key"
      echo "serials added to $secrets"
    '';
  };

  spec = writeText "opencore-spec.json" (
    builtins.toJSON {
      inherit donor settings;
      amdPatches = "${amdVanilla}/patches.plist";
      cores = 8;
      drivers = "${opencore}/X64/EFI/OC/Drivers";
      #! injected in this order, Lilu goes before its plugins
      kexts = [
        { path = "${lilu}/Lilu.kext"; }
        { path = "${virtualSmc}/Kexts/VirtualSMC.kext"; }
        #? amd gpu
        #! keep before AppleALC, macOS rebooted during boot with the reverse order
        { path = "${nootedRed}/NootedRed.kext"; }
        #? battery
        { path = "${ecEnabler}/ECEnabler.kext"; }
        { path = "${virtualSmc}/Kexts/SMCBatteryManager.kext"; }
        #? sound
        { path = "${appleAlc}/AppleALC.kext"; }
        #? Fn brightness keys
        { path = "${brightnessKeys}/BrightnessKeys.kext"; }
        { path = "${amdTscSync}/AmdTscSync.kext"; }
        { path = "${usbToolBox}/USBToolBox.kext"; }
        { path = "${donor}/Kexts/UTBMap.kext"; }
        {
          #? wifi
          maxKernel = "23.99.99";
          minKernel = "23.4.0";
          path = "${airportItlwm}/AirportItlwm.kext";
        }
        #? bluetooth
        { path = "${brcmPatchRam}/BlueToolFixup.kext"; }
        { path = "${intelBluetooth}/IntelBluetoothFirmware.kext"; }
        { path = "${intelBluetooth}/IntelBTPatcher.kext"; }
        {
          #? touchpad
          path = "${voodooI2c}/VoodooI2C.kext";
          plugins = [
            "VoodooInput"
            "VoodooI2CServices"
            "VoodooGPIO"
          ];
        }
        { path = "${voodooI2c}/VoodooI2CHID.kext"; }
      ];
      sample = "${opencore}/Docs/Sample.plist";
    }
  );
in
runCommand "opencore-efi-${version}"
  {
    nativeBuildInputs = [ python3 ];
    passthru = { inherit generateSerials opencore; };
  }
  ''
    oc=$out/EFI/OC
    mkdir --parents $out/EFI/BOOT/ $oc/{ACPI,Drivers,Kexts}/
    cp ${opencore}/X64/EFI/BOOT/BOOTx64.efi $out/EFI/BOOT/
    cp ${opencore}/X64/EFI/OC/OpenCore.efi $oc/
    #? hide OpenCore itself from its own menu
    printf Disabled > $out/EFI/BOOT/.contentVisibility

    python3 ${./build-config.py} ${spec} $oc
    ${opencore}/Utilities/ocvalidate/ocvalidate.linux $oc/config.plist
  ''

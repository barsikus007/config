import json
import plistlib
import shutil
import sys
from pathlib import Path
from typing import Any

spec = json.loads(Path(sys.argv[1]).read_text())
oc = Path(sys.argv[2])


def zero(value):
    if isinstance(value, dict):
        return {key: zero(item) for key, item in value.items()}
    return type(value)()


# ? Sample.plist lists of dicts are examples, not defaults
def without_examples(value):
    if isinstance(value, dict):
        return {key: without_examples(item) for key, item in value.items()}
    if isinstance(value, list) and value and isinstance(value[0], dict):
        return []
    return value


# ? json has no bytes, so data fields are hex strings and Sample.plist tells which ones they are
# ? fields missing there are written as { data = "<hex>"; }
def merge(base: bytes | dict | list | str | int | None, override: Any) -> Any:
    if isinstance(base, bytes):
        return bytes.fromhex(override)
    if isinstance(override, dict) and override.keys() == {"data"}:
        return bytes.fromhex(override["data"])
    if isinstance(base, dict):
        return {
            key: merge(base.get(key), override[key]) if key in override else without_examples(base[key])
            for key in base | override
        }
    if isinstance(base, list) and base and isinstance(base[0], dict):
        return [merge(zero(base[0]), item) for item in override]
    return override


def kext_entry(bundle, kext):
    info = plistlib.loads((oc / "Kexts" / bundle / "Contents/Info.plist").read_bytes())
    executable = info.get("CFBundleExecutable")
    return {
        "Arch": "Any",
        "BundlePath": bundle,
        "Comment": "",
        "Enabled": True,
        "ExecutablePath": f"Contents/MacOS/{executable}" if executable else "",
        "MaxKernel": kext.get("maxKernel", ""),
        "MinKernel": kext.get("minKernel", ""),
        "PlistPath": "Contents/Info.plist",
    }


def install_kext(kext):
    source = Path(kext["path"])
    shutil.copytree(source, oc / "Kexts" / source.name)
    plugins = [f"{source.name}/Contents/PlugIns/{name}.kext" for name in kext.get("plugins", [])]
    return [kext_entry(bundle, kext) for bundle in [*plugins, source.name]]


sample = plistlib.loads(Path(spec["sample"]).read_bytes())
config = merge(sample, spec["settings"])

donor = Path(spec["donor"])
config["ACPI"]["Patch"] = plistlib.loads((donor / "config.plist").read_bytes())["ACPI"]["Patch"]
for table in config["ACPI"]["Add"]:
    shutil.copy(donor / "ACPI" / table["Path"], oc / "ACPI")

for driver in config["UEFI"]["Drivers"]:
    shutil.copy(Path(spec["drivers"]) / driver["Path"], oc / "Drivers")

config["Kernel"]["Add"] = [entry for kext in spec["kexts"] for entry in install_kext(kext)]

patches = plistlib.loads(Path(spec["amdPatches"]).read_bytes())["Kernel"]["Patch"]
core_patches = [patch for patch in patches if "cpuid_cores_per_package" in patch["Comment"]]
assert core_patches, "no core count patches found"
for patch in core_patches:
    patch["Replace"] = patch["Replace"][:1] + bytes([spec["cores"]]) + patch["Replace"][2:]
config["Kernel"]["Patch"] = patches

(oc / "config.plist").write_bytes(plistlib.dumps(config))

{ pkgs, ... }:
let
  inherit (pkgs) lib;
  #? only the main [Desktop Entry] group, so desktop actions keep their own keys
  patchDesktopItem =
    package: name: keys:
    let
      replace =
        key: value:
        "/^\\[Desktop Entry\\]/,/^\\[/s|^${key}=.*|${key}=${lib.escape [ "\\" "|" "&" ] value}|";
      args = lib.concatMap (expr: [
        "-e"
        expr
      ]) (lib.mapAttrsToList replace keys);
    in
    (pkgs.runCommand name { } ''
      mkdir --parents $out
      sed ${lib.escapeShellArgs args} ${package}/share/applications/${name} > $out/${name}
    '')
    + /${name};

  #! discord grabs the nvidia dGPU and never lets go: starting a stream makes its renderer
  #! dlopen libcuda + libnvidia-encode (NVENC) and open /dev/nvidia0, and those fds survive
  #! leaving the stream - the card stays in D0 until discord itself exits
  #? three separate paths have to be shut, one env var each:
  #?   CUDA_VISIBLE_DEVICES=""        - cuInit() returns 100 (no device), no /dev/nvidia* fds at all
  #?   VK_LOADER_DRIVERS_DISABLE      - hides nvidia_icd from the vulkan loader (webgpu/ANGLE-vulkan)
  #?   __EGL_VENDOR_LIBRARY_FILENAMES - glvnd sees only mesa, so EGL cannot land on nvidia
  #! renderD128 (amdgpu) is left alone, so compositing still runs on the Vega iGPU as before
  #? mesa path, not /run/opengl-driver: callers are home-manager modules, no hardware.graphics there
  igpuOnly = {
    CUDA_VISIBLE_DEVICES = "";
    VK_LOADER_DRIVERS_DISABLE = "*nvidia*";
    __EGL_VENDOR_LIBRARY_FILENAMES = "${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json";
  };
in
{
  inherit igpuOnly patchDesktopItem;
  replaceDesktopItem =
    package: name: newExec:
    patchDesktopItem package name { Exec = newExec; };

  #? xdg.dataFile entries: src resized to every size
  hicolorIcons =
    name: src: sizes:
    lib.listToAttrs (
      map (size: {
        name = "icons/hicolor/${size}/apps/${name}.png";
        value.source = pkgs.runCommandLocal "${name}-icon-${size}.png" {
          nativeBuildInputs = [ pkgs.imagemagick ];
        } "magick ${src} -resize ${size} png:$out";
      }) sizes
    );

  #? postFixup on the package option, so nixcord still does its own .override on top
  #? (vencord/openASAR/commandLineArgs) - the wrapper survives it
  pinToIgpu =
    package:
    package.overrideAttrs (previousAttrs: {
      postFixup = (previousAttrs.postFixup or "") + ''
        for b in "$out"/bin/*; do
          wrapProgram "$b" ${
            lib.concatStringsSep " " (lib.mapAttrsToList (n: v: "--set ${n} '${v}'") igpuOnly)
          }
        done
      '';
    });
}

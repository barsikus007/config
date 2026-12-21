{
  lib,
  pkgs,
  config,
  ...
}:
#? enables mutable = true and merge on home.file and xdg.*File
#? `mutable = true` is based on https://gist.github.com/piousdeer/b29c272eaeba398b864da6abf6cb5daa
let
  mergeFormat =
    target:
    let
      suffix = builtins.match ".+[.]([^.]+)" (baseNameOf target);
      ext = if suffix == null then "json" else lib.toLower (builtins.head suffix);
      json5 = {
        format = "json";
        reader = "${lib.getExe pkgs.python3Packages.json5} --as-json";
      };
      formats = {
        inherit json5;
        jsonc = json5;
        json.format = "json";
        toml.format = "toml";
        yaml.format = "yaml";
        yml.format = "yaml";
        cbor.format = "cbor";
      };
    in
    formats.${ext} or (throw "${target}: unsupported file format for merge");

  fileAttrsType = lib.types.attrsOf (
    lib.types.submodule (
      { config, ... }:
      {
        options.mutable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Whether to copy the file without the read-only attribute instead of
            symlinking. If set to `true`, `force` is automatically enabled.
          '';
        };

        options.merge = lib.mkOption {
          type = lib.types.nullOr (lib.types.attrsOf (pkgs.formats.json { }).type);
          default = null;
          description = ''
            merge declared keys on activation, replacing arrays and discarding comments and formatting
            infer JSON, TOML, YAML or CBOR from target, default to JSON without an extension
            read JSONC and JSON5 as JSON5 and write plain JSON
          '';
        };

        config = {
          force = lib.mkIf config.mutable true;
          source = lib.mkIf (config.merge != null) (
            let
              inherit (mergeFormat config.target) format;
            in
            pkgs.runCommandLocal "settings.${format}"
              {
                value = builtins.toJSON config.merge;
                passAsFile = [ "value" ];
              }
              ''
                ${lib.getExe pkgs.buildPackages.jaq} --to ${format} '.' "$valuePath" > "$out"
              ''
          );
        };
      }
    )
  );
in
{
  options = {
    xdg = lib.genAttrs [
      "configFile"
      "dataFile"
      "stateFile"
      "cacheFile"
    ] (_: lib.mkOption { type = fileAttrsType; });
    home.file = lib.mkOption {
      type = fileAttrsType;
      # keep linkGeneration from replacing the file before the merge
      apply = lib.mapAttrs (
        _: file:
        file
        // {
          enable = file.enable && file.merge == null;
          merge = if file.enable then file.merge else null;
        }
      );
    };
  };

  config =
    let
      #? home.file already collects entries from xdg.configFile, xdg.dataFile, xdg.stateFile, xdg.cacheFile
      allFiles = builtins.attrValues (config.home.file or { });

      mutableFiles = builtins.filter (file: file.enable && file.mutable) allFiles;
      mergeFiles = builtins.filter (file: file.merge != null) allFiles;
      targets = map (file: file.target) (builtins.filter (file: file.enable) allFiles ++ mergeFiles);

      mergeFile =
        file:
        lib.hm.generators.mkImpureConfigMerger (
          mergeFormat file.target
          // {
            inherit pkgs;
            path = "${config.home.homeDirectory}/${file.target}";
            empty = "{}";
            mode = "600";
            staticSettings = file.source;
            jqOperation = "$dynamic * $static";
          }
        );

      toCommand =
        file:
        let
          source = lib.escapeShellArg file.source;
          target = lib.escapeShellArg "${config.home.homeDirectory}/${file.target}";
        in
        ''
          verboseEcho "${source} -> ${target}"
          run cp --remove-destination --no-preserve=mode ${source} ${target}
        '';
    in
    {
      assertions = map (file: {
        assertion = !file.mutable && file.text == null && lib.count (t: t == file.target) targets == 1;
        message = "${file.target}: merge conflicts with mutable, text or another file at this path";
      }) mergeFiles;

      home.activation.mergeFiles = lib.mkIf (mergeFiles != [ ]) (
        lib.hm.dag.entryAfter [ "linkGeneration" ] (lib.concatMapStrings mergeFile mergeFiles)
      );

      home.activation.mutableFileGeneration = lib.mkIf (mutableFiles != [ ]) (
        lib.hm.dag.entryAfter [ "linkGeneration" ] (
          ''
            echo "Copying mutable home files for $HOME"
          ''
          + lib.concatLines (map toCommand mutableFiles)
        )
      );
    };
}

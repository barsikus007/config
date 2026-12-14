{ pkgs, ... }:
{
  home.packages = with pkgs; [
    #? custom CLI renders
    rich-cli

    #? CLI renders for yazi
    exiftool
    ueberzugpp

    #? optional deps from yazi package
    jq
    poppler-utils
    _7zz
    ffmpeg-headless
    fd
    ripgrep
    fzf
    zoxide
    imagemagick
    chafa
    resvg
  ];
  programs.yazi = {
    enable = true;
    settings = {
      mgr.show_hidden = true;
      mgr.linemode = "size_mtime";
      plugin.prepend_previewers = [
        {
          url = "*.csv";
          run = "rich-preview";
        }
        {
          url = "*.md";
          run = "rich-preview";
        }
        {
          url = "*.rst";
          run = "rich-preview";
        }
        {
          url = "*.ipynb";
          run = "rich-preview";
        }
        {
          url = "*.json";
          run = "rich-preview";
        }
      ];
    };
    # TODO: unstable: time-travel: remount can break ZFS snapshot automount on Linux 7.3
    #? https://github.com/openzfs/zfs/issues/20154
    #? fix: https://github.com/openzfs/zfs/pull/20210
    #! sudo mount.zfs -s -o remount zroot/persistent /persistent/
    plugins = { inherit (pkgs.yaziPlugins) smart-enter rich-preview time-travel; };
    #? https://github.com/sxyazi/yazi/tree/shipped/yazi-config/preset
    keymap = {
      mgr = {
        prepend_keymap = [
          {
            on = "<F2>";
            run = "rename";
            desc = "Rename file or folder";
          }
          #? https://github.com/sxyazi/yazi/issues/1758#issuecomment-2407103834
          {
            on = "<Enter>";
            run = "plugin smart-enter";
            desc = "Enter the child directory, or open the file";
          }
          {
            on = [
              "m"
              "a"
            ];
            run = "linemode size_mtime";
            desc = "Linemode: size and mtime";
          }
          {
            on = [
              "z"
              "z"
            ];
            run = "plugin fzf";
            desc = "Jump to a file/directory via fzf";
          }
          {
            on = [
              "z"
              "h"
            ];
            run = "plugin time-travel prev";
            desc = "Go to previous snapshot";
          }
          {
            on = [
              "z"
              "l"
            ];
            run = "plugin time-travel next";
            desc = "Go to next snapshot";
          }
          {
            on = [
              "z"
              "s"
            ];
            run = "plugin time-travel select";
            desc = "Select a snapshot";
          }
          {
            on = [
              "z"
              "e"
            ];
            run = "plugin time-travel exit";
            desc = "Exit browsing snapshots";
          }
        ];
      };
    };
    #? https://github.com/sxyazi/yazi/blob/157156b5b8f36db15b2ba425c7d15589039a9e1e/yazi-plugin/preset/components/linemode.lua#L25
    initLua = /* lua */ ''
      function strip_date_year(time_to_format)
        local time = math.floor(time_to_format or 0)
        if time == 0 then
          return ""
        elseif os.date("%Y", time) == os.date("%Y") then
          return os.date("%m-%d %H:%M", time)
        else
          return os.date("%Y-%m-%d", time)
        end
      end
      function Linemode:btime()
        return strip_date_year(self._file.cha.btime)
      end
      function Linemode:mtime()
        return strip_date_year(self._file.cha.mtime)
      end

      function Linemode:size_mtime()
        local SIZE_WIDTH = 7
        local DATE_WIDTH = 11 -- "01-01 09:41"
        local format_str = "%" .. SIZE_WIDTH .. "s  %" .. DATE_WIDTH .. "s"
        return string.format(format_str, self:size(), self:mtime())
      end
    '';
  };
}

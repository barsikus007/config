{
  lib,
  pkgs,
  self,
  config,
  username,
  flakePath,
  ...
}:
#? copy flake repo from store into expected location
let
  user = config.users.users.${username};
  uid = toString user.uid;
  gid = toString config.users.groups.${user.group}.gid;
in
{
  system.activationScripts.copyFlake = {
    deps = [ "users" ];
    text = ''
      #? skip real config repo
      if [ ! -e "$(dirname ${flakePath})/.git" ] && [ ! -e "${flakePath}/.git" ]; then
        install --directory --owner=${uid} --group=${gid} --mode=0755 $(dirname ${flakePath}) ${flakePath}
        #? --checksum because /nix/store files share epoch mtime
        ${lib.getExe pkgs.rsync} --archive --checksum --delete --chmod=u+w --chown=${uid}:${gid} ${self.outPath}/. ${flakePath}
      fi
    '';
  };
}

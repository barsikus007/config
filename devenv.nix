{ ... }:
let
  script = entry: {
    enable = true;
    inherit entry;
    pass_filenames = false;
  };
in
{
  git-hooks.hooks = {
    compile-shell-aliases-from-nix = script "./linux/hooks/compile-aliases.sh";
    compile-soft-envs-from-nix = script "./linux/hooks/compile-soft-envs.sh";
    compile-script-aliases-from-ts = script "./nix/hooks/compile-script-aliases.ts";
    compile-git-config-from-nix = script "./linux/hooks/compile-git-config.sh";
    # TODO: remove that (uncomment)
    # nix-lint = script "nix-lint";
    editorconfig-checker.enable = true;
  };
}

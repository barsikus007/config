{
  fetchFromGitHub,
  editline,
}:
#! https://github.com/NixOS/nixpkgs/pull/453935
#? after it lands drop version/src, keep postPatch (ctrl+backspace/delete are missing upstream)
editline.overrideAttrs (previousAttrs: {
  version = "2.1.0";
  src = fetchFromGitHub {
    owner = "troglobit";
    repo = "editline";
    rev = "2.1.0";
    hash = "sha256-elREUDoHseXQzq0vXw6scz+FbyIgrt8BOrL1Qk5wOfE=";
  };
  postPatch = (previousAttrs.postPatch or "") + ''
    substituteInPlace src/editline.c \
      --replace-fail "static char     *editinput(int complete);" "static char *editinput(int complete); static el_status_t fd_kill_word(void);" \
      --replace-fail "{   CTL('H'),       bk_del_char     }," "{   CTL('H'),       bk_kill_word    }," \
      --replace-fail "case '3':  tty_get(); return del_char(); /* Delete */" "case '3': { int n = tty_get(); if (n == ';') { (void)tty_get(); (void)tty_get(); return fd_kill_word(); } return del_char(); }"
  '';
})

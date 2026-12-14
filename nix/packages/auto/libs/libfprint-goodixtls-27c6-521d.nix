{
  lib,
  stdenv,
  fetchFromGitHub,
  cairo,
  glib,
  gusb,
  libgudev,
  meson,
  ninja,
  openssl,
  pixman,
  pkg-config,
  withTests ? true,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "libfprint-goodixtls-27c6-521d";
  version = "1.94.9";
  src = fetchFromGitHub {
    owner = "barsikus007";
    repo = "libfprint";
    rev = "merge/upstream-${finalAttrs.version}";
    hash = "sha256-Zov/PfvKBfnoRUyUGsOsofrTt80kHq0eKCKlRXyvnio=";
  };
  __structuredAttrs = true;
  strictDeps = true;
  # 1. disable software thermal limit to prevent timeout on lockscreen
  # 2. cancel in-flight USB transfer on deactivate
  # 3. prevent deadlock in TLS server shutdown on verify cancellation
  # 4. stop the read loop when the device is gone after suspend
  patches = [ ./libfprint-goodixtls-27c6-521d.patch ];
  nativeBuildInputs = [
    meson
    ninja
    pkg-config
  ];
  buildInputs = [
    glib
    gusb

    pixman
    openssl
    libgudev
  ]
  ++ lib.optionals withTests [
    cairo
  ];
  mesonFlags = [
    # disable building GObject Introspection repository
    (lib.mesonBool "introspection" false)
    # set correct udev rules path for nix
    (lib.mesonOption "udev_rules_dir" "${placeholder "out"}/lib/udev/rules.d")
    # set correct udev hwdb path for nix
    (lib.mesonOption "udev_hwdb_dir" "${placeholder "out"}/lib/udev/hwdb.d")
    # don't build API docs
    (lib.mesonBool "doc" false)
    # don't install tests
    (lib.mesonBool "installed-tests" withTests)
  ];
  # https://gcc.gnu.org/gcc-14/porting_to.html#incompatible-pointer-types
  env.NIX_CFLAGS_COMPILE = "-Wno-error=incompatible-pointer-types";
  mesonBuildType = "release";
  meta = {
    description = "(27c6:521d) Library for fingerprint readers";
    homepage = "https://github.com/infinytum/libfprint/tree/driver/goodix-521d";
    license = lib.licenses.lgpl21Only;
    maintainers = with lib.maintainers; [ barsikus007 ];
    platforms = lib.platforms.linux;
  };
})

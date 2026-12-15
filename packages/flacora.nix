{
  lib,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  makeWrapper,
  sqlite,
  dbus,
  fontconfig,
  libxkbcommon,
  wayland,
  vulkan-loader,
  libGL,
  alsa-lib,
  at-spi2-core,
  cairo,
  cups,
  expat,
  glib,
  libgbm,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,
  nspr,
  nss,
  pango,
  systemd,
  ffmpeg-headless,
}:

rustPlatform.buildRustPackage (finalAttrs: {
  pname = "flacora";
  version = "1.0.5";

  src = fetchFromGitHub {
    owner = "spotbye";
    repo = "Flacora";
    tag = "v${finalAttrs.version}";
    hash = "sha256-MvTCqUM4Blu8MK4n8rHGVUJL3RL/4gMbqYsha2xtJLo=";
  };

  cargoHash = "sha256-3SXv0hhrVnRqcgW1tW+5+EJIW63EhP1EJ1JgZZJNv4c=";

  # rune-text and rune-fx include_bytes! fonts and shaders from the sibling
  # `rune` crate by its workspace path (../rune), but the cargo vendor dir
  # names it rune-0.0.1. -T fails the build once a `rune` dir shows up there.
  postPatch = ''
    vendor=$NIX_BUILD_TOP/$(stripHash $cargoDeps)/source-git-0
    chmod u+w $vendor
    ln -sT rune-0.0.1 $vendor/rune
  '';

  nativeBuildInputs = [
    pkg-config
    makeWrapper
  ];
  buildInputs = [
    libxkbcommon
    sqlite
  ];

  # The rest of the windowing, GPU, font and D-Bus stack is dlopened.
  postFixup = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        dbus
        fontconfig
        libGL
        vulkan-loader
        wayland
      ]
    } $out/bin/flacora

    # Browser-backed extensions download CloakBrowser, a stock FHS Chromium, into
    # ~/.local/share/flacora/cloakbrowser and run it through nix-ld; these are its
    # NEEDED libs. The env reaches it through the extension processes.
    wrapProgram $out/bin/flacora \
      --prefix PATH : ${lib.makeBinPath [ ffmpeg-headless ]} \
      --prefix NIX_LD_LIBRARY_PATH : ${
      lib.makeLibraryPath [
        alsa-lib
        at-spi2-core
        cairo
        cups
        dbus
        expat
        glib
        libgbm
        libx11
        libxcb
        libxcomposite
        libxdamage
        libxext
        libxfixes
        libxkbcommon
        libxrandr
        nspr
        nss
        pango
        systemd
      ]
    }
  '';

  # hicolor has no 1024x1024 dir; the icon is 1024px, so it goes in at 512@2.
  postInstall = ''
    install -Dm444 assets/flacora.desktop -t $out/share/applications
    install -Dm444 assets/appicon.png $out/share/icons/hicolor/512x512@2/apps/flacora.png
  '';

  meta = {
    description = "Download tracks in FLAC from Tidal, Qobuz, Amazon Music and Deezer";
    homepage = "https://github.com/spotbye/Flacora";
    license = lib.licenses.mit;
    mainProgram = "flacora";
    platforms = lib.platforms.linux;
  };
})

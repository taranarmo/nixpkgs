{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  cmake,
  pkg-config,
  wayland-scanner,
  wrapGAppsHook3,
  writableTmpDirAsHomeHook,
  sbcl,
  cef-binary,
  libghostty-vt,
  enchant,
  libfixposix,
  libffi,
  openssl,
  sqlite,
  wayland,
  libx11,
  gtk3,
  gsettings-desktop-schemas,
  glib-networking,
  xdg-utils,
  testers,
  nixosTests,
}:

let
  # Nixpkgs enables mark-region-gc on SBCL by default, which causes
  # save-lisp-and-die (gc_and_save) to emit a ~2.5 GiB sparse image or fail
  # heap verification. Rebuild SBCL locally with gencgc (upstream default),
  # bootstrapping with the prebuilt nixpkgs sbcl for speed.
  sbcl' =
    (sbcl.override {
      bootstrapLisp = "${lib.getExe sbcl} --disable-debugger --no-userinit --no-sysinit";
    }).overrideAttrs
      {
        markRegionGC = false;
        doCheck = false;
      };

  runtimeLibs = [
    openssl
    sqlite
    libfixposix
    enchant
    libffi
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "nyxt";
  version = "5.3.3";

  src = fetchFromGitHub {
    owner = "atlas-engineer";
    repo = "nyxt";
    tag = finalAttrs.version;
    hash = "sha256-aTHHR5nUb6+Cd1yr2Dcqe1k1FXdYQ/xqIrwP5+MhC9g=";
  };

  ociclDeps = fetchurl {
    url = "https://github.com/atlas-engineer/nyxt/releases/download/${finalAttrs.version}/nyxt-${finalAttrs.version}-ocicl.tar.gz";
    hash = "sha256-7Y6JJj56V8zmS/f8Vt2liwssFE/U4nfh1uFfaLP5Otw=";
  };

  nativeBuildInputs = [
    cmake
    pkg-config
    wayland-scanner
    wrapGAppsHook3
    writableTmpDirAsHomeHook
  ];

  buildInputs = [
    sbcl'
    cef-binary
    libghostty-vt
    wayland
    libx11
    # for gappsWrapper
    gtk3
    gsettings-desktop-schemas
    glib-networking
  ]
  ++ runtimeLibs;

  dontUseCmakeConfigure = true;

  # prevent corrupting core in exe
  dontStrip = true;

  postUnpack = ''
    tar -xzf "${finalAttrs.ociclDeps}" -C "$sourceRoot"
    chmod -R u+w "$sourceRoot/ocicl"
  '';

  patches = [ ./cef-library-env.patch ];

  postPatch = ''
    patch -d ocicl/cl-cef-* -p1 < ${./cl-cef-optional-preview.patch}
  '';

  env = {
    NYXT_VERSION = finalAttrs.version;
    NYXT_RENDERER = "cef";
    CEF_ROOT = cef-binary;
    OCICL = "true";
    OCICL_RUNTIME = "${./ocicl-runtime.lisp}";
    LISP_FLAGS = "--dynamic-space-size 4096 --no-userinit --non-interactive";
    LD_LIBRARY_PATH = lib.makeLibraryPath (runtimeLibs ++ [ libghostty-vt ]);
  };

  makeFlags = [ "nyxt" ];

  preBuild = ''
    export ASDF_OUTPUT_TRANSLATIONS="$(pwd):$(pwd)"
    export CMAKE_BUILD_PARALLEL_LEVEL="$NIX_BUILD_CORES"
    make -C ocicl/cl-clipboard-*
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 nyxt "$out/bin/nyxt"
    install -Dm755 ocicl/cl-clipboard-*/libcl-clipboard.so "$out/lib/nyxt/libcl-clipboard.so"
    install -Dm755 -t "$out/lib/nyxt/cef" ocicl/cl-cef-*/build/{libcl-cef.so,cl-cef-helper}
    ln -s "${cef-binary}/${cef-binary.buildType}/"* "${cef-binary}/Resources/"* "$out/lib/nyxt/cef/"

    install -Dm644 assets/nyxt.desktop "$out/share/applications/nyxt.desktop"
    install -Dm644 assets/nyxt.metainfo.xml "$out/share/metainfo/nyxt.metainfo.xml"
    install -Dm644 assets/glyphs/nyxt.svg "$out/share/icons/hicolor/scalable/apps/nyxt.svg"
    for size in 16 32 128 256 512; do
      install -Dm644 "assets/icons/nyxt_''${size}x''${size}.png" \
        "$out/share/icons/hicolor/''${size}x''${size}/apps/nyxt.png"
    done

    mkdir -p "$out/share/nyxt"
    cp -r nyxt.asd source libraries "$out/share/nyxt/"
    find "$out/share/nyxt/libraries" -type f \( -name '*.o' -o -name '*.c' -o -name '*.h' -o -name '*.fasl' \) -delete

    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --set CL_CEF_LIBRARY "$out/lib/nyxt/cef/libcl-cef.so"
      --set CL_CLIPBOARD_LIBRARY "$out/lib/nyxt/libcl-clipboard.so"
      --set LIBGHOSTTY_VT "${libghostty-vt}/lib/libghostty-vt.so.1"
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}"
      --prefix PATH : "${lib.makeBinPath [ xdg-utils ]}"
    )
  '';

  passthru = {
    tests = {
      version = testers.testVersion { package = finalAttrs.finalPackage; };
      inherit (nixosTests) nyxt;
    };
  };

  meta = {
    description = "Infinitely extensible web browser in Common Lisp";
    mainProgram = "nyxt";
    homepage = "https://nyxt-browser.com";
    changelog = "https://github.com/atlas-engineer/nyxt/releases/tag/${finalAttrs.version}";
    license = lib.licenses.bsd3;
    maintainers = with lib.maintainers; [
      lewo
      dariof4
    ];
    platforms = cef-binary.meta.platforms;
  };
})

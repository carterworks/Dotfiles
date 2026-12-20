{
  pkgs,
  lib,
}:

let
  pname = "crypt";
  version = "0.2.2";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  # anomalyco/crypt publishes its desktop builds through its own release
  # service, not GitHub releases. The stable channel names each platform's
  # artifact under a fixed URL, so ./update reads the version from the same
  # feed the artifact comes from.
  channel = "https://anoma.ly/release/crypt/desktop/stable";

  platformPackages = {
    aarch64-darwin = {
      target = "macos-arm64";
      hash = "sha256-G2TWdzTxgBNZP9SNuiqNiXqAeSmr25Hc6enWE0kIaIU=";
    };
    x86_64-linux = {
      target = "linux-x64-deb";
      hash = "sha256-wT6CxoIFaTz9tFUkoQmILg8vC2M7p1xeQ0xv2SfKvIc=";
    };
  };

  platform = packageUtils.selectPlatformPackage pname platformPackages;

  src = pkgs.fetchurl {
    url = "${channel}/${platform.target}";
    inherit (platform) hash;
  };

  meta = {
    description = "Local-first mail client: a server on each machine, any app as a window onto it";
    homepage = "https://anoma.ly/crypt";
    license = lib.licenses.unfree;
    mainProgram = "inbox";
    platforms = builtins.attrNames platformPackages;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  updateInfo = {
    source = "release-json";
    url = "${channel}.json";
  };
in
if pkgs.stdenv.hostPlatform.isDarwin then
  pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      src
      meta
      ;

    nativeBuildInputs = [
      pkgs.unzip
      pkgs.makeWrapper
    ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    # Keep the notarised bundle byte-identical so its signature stays valid.
    dontFixup = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/Applications" "$out/bin"
      unzip -q "$src" -d "$out/Applications"
      # The bundle is a multicall binary that dispatches on argv[0], as its
      # Helpers/inboxctl symlink does.
      makeWrapper "$out/Applications/Crypt.app/Contents/MacOS/inbox" "$out/bin/inbox"
      makeWrapper "$out/Applications/Crypt.app/Contents/MacOS/inbox" "$out/bin/inboxctl" \
        --argv0 inboxctl

      runHook postInstall
    '';

    doInstallCheck = true;
    # Do not execute the notarised .app inside $out: macOS attaches the
    # SIP-protected com.apple.macl xattr on launch, which makes Nix's
    # post-build chflags fail with EPERM.
    installCheckPhase = ''
      runHook preInstallCheck

      test -x "$out/bin/inbox"
      test -x "$out/bin/inboxctl"
      /usr/bin/codesign --verify --deep --strict "$out/Applications/Crypt.app"

      runHook postInstallCheck
    '';

    passthru = { inherit updateInfo; };
  }
else
  let
    # Libraries loaded via dlopen rather than DT_NEEDED: wgpu-native dlopens
    # Vulkan, EGL and Wayland-EGL; inbox dlopens GTK3 for native dialogs and
    # libsecret for the Secret Service keyring.
    dlopenLibraries = with pkgs; [
      gtk3
      libglvnd
      libsecret
      vulkan-loader
      wayland
    ];
  in
  pkgs.stdenv.mkDerivation {
    inherit
      pname
      version
      src
      meta
      ;

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.dpkg
      pkgs.wrapGAppsHook3
    ];
    buildInputs = with pkgs; [
      dbus
      fontconfig
      freetype
      gsettings-desktop-schemas
      gtk3
      harfbuzz
      libxcb
      libxkbcommon
      openssl
      sqlite
      wayland
    ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall

      dpkg-deb --extract "$src" "$TMPDIR/deb"

      # The binary finds its web UI as ../share/crypt/web next to bin/, and
      # libwgpu_native through its $ORIGIN/../lib/crypt RUNPATH.
      install -Dm755 "$TMPDIR/deb/usr/bin/inbox" "$out/bin/inbox"
      ln -s inbox "$out/bin/inboxctl"
      install -Dm755 "$TMPDIR/deb/usr/lib/crypt/libwgpu_native.so" "$out/lib/crypt/libwgpu_native.so"

      mkdir -p "$out/share"
      cp -R "$TMPDIR/deb/usr/share/crypt" "$out/share/crypt"
      cp -R "$TMPDIR/deb/usr/share/fonts" "$out/share/fonts"
      install -Dm644 "$TMPDIR/deb/usr/share/icons/hicolor/512x512/apps/ly.anoma.inbox.png" \
        "$out/share/icons/hicolor/512x512/apps/ly.anoma.inbox.png"
      install -Dm644 "$TMPDIR/deb/usr/share/applications/ly.anoma.inbox.desktop" \
        "$out/share/applications/ly.anoma.inbox.desktop"
      substituteInPlace "$out/share/applications/ly.anoma.inbox.desktop" \
        --replace-fail 'Exec=/usr/bin/inbox' 'Exec=inbox'

      runHook postInstall
    '';

    # dlopen searches the calling object's RUNPATH rather than the executable's,
    # and autoPatchelfHook's runtimeDependencies only patches executables;
    # appendRunpaths covers both bin/inbox and libwgpu_native.so.
    appendRunpaths = [
      "$ORIGIN/../lib/crypt"
    ]
    ++ map (p: "${lib.getLib p}/lib") dlopenLibraries;

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck

      "$out/bin/inbox" --version
      "$out/bin/inboxctl" --version

      runHook postInstallCheck
    '';

    passthru = { inherit updateInfo; };
  }

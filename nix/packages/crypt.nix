{
  pkgs,
  lib,
}:

let
  pname = "crypt";
  version = "0.2.7";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  releases = "https://anoma.ly/release/crypt";
  channel = "${releases}/desktop/stable";

  platformPackages = {
    aarch64-darwin = {
      target = "macos-arm64";
      file = "Crypt-macos-arm64.zip";
      hash = "sha256-KtkQnAU2YJsvyOtCnkV6iRNn+bsGBCDKRfeFIBCbb/w=";
    };
    x86_64-linux = {
      target = "linux-x64-deb";
      file = "Crypt-linux-x64.deb";
      hash = "sha256-uFmNCz9gQJGCnQp7hyjpMbWFc/P4W1E/J0ebmZ+MTgk=";
    };
  };

  platform = packageUtils.selectPlatformPackage pname platformPackages;

  src = pkgs.fetchurl {
    url = "${releases}/files/${
      builtins.convertHash {
        inherit (platform) hash;
        toHashFormat = "base16";
      }
    }/${platform.file}";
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
    latestUrl = "${channel}/${platform.target}";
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
    dontFixup = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/Applications" "$out/bin"
      unzip -q "$src" -d "$out/Applications"
      makeWrapper "$out/Applications/Crypt.app/Contents/MacOS/inbox" "$out/bin/inbox"
      makeWrapper "$out/Applications/Crypt.app/Contents/MacOS/inbox" "$out/bin/inboxctl" \
        --argv0 inboxctl

      runHook postInstall
    '';

    # Never run the .app from $out: macOS tags it and the build's chflags then fails.
    doInstallCheck = true;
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

    installPhase = ''
      runHook preInstall

      dpkg-deb --extract "$src" "$TMPDIR/deb"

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

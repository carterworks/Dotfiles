{
  pkgs,
  lib,
}:

let
  pname = "t3code-nightly";
  version = "0.1.18-nightly.20261221.6587";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  appName = "T3 Code (Nightly)";

  platformPackages = {
    aarch64-darwin = {
      asset = "T3-Code-${version}-arm64.zip";
      hash = "sha256-VSF6QpXLHl5DxSndpTLxBIo+gEMbXU6Ux6P74ULaccA=";
    };
    x86_64-linux = {
      asset = "T3-Code-Nightly-x86_64.AppImage";
      hash = "sha256-Xd5DavoDbJx5wMX3BOawTcIUrdIWHNVju/Yzgcja7mQ=";
    };
  };

  platformPackage = packageUtils.selectPlatformPackage pname platformPackages;

  src = packageUtils.fetchGitHubRelease {
    owner = "pingdotgg";
    repo = "t3code";
    inherit version;
    inherit (platformPackage) asset hash;
  };

  meta = {
    description = "Nightly desktop control surface for local coding agents";
    homepage = "https://t3.codes";
    changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${version}";
    license = lib.licenses.mit;
    mainProgram = "t3code-desktop";
    platforms = builtins.attrNames platformPackages;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  updateInfo = {
    source = "github-release";
    owner = "pingdotgg";
    repo = "t3code";
    channel = "nightly";
    tagPrefix = "v";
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
    dontFixup = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/Applications" "$out/bin"
      unzip -q "$src" -d "$out/Applications"
      makeWrapper "$out/Applications/${appName}.app/Contents/MacOS/${appName}" \
        "$out/bin/t3code-desktop"

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck

      test -x "$out/Applications/${appName}.app/Contents/MacOS/${appName}"
      test -x "$out/bin/t3code-desktop"
      /usr/bin/codesign --verify --deep --strict "$out/Applications/${appName}.app"

      runHook postInstallCheck
    '';

    passthru = { inherit updateInfo; };
  }
else
  let
    contents = pkgs.appimageTools.extract { inherit pname version src; };
  in
  pkgs.appimageTools.wrapType2 {
    inherit
      pname
      version
      src
      meta
      ;

    executableName = "t3code-desktop";

    extraInstallCommands = ''
      for icon in ${contents}/usr/share/icons/hicolor/*/apps/t3code.png; do
        [ -e "$icon" ] || continue
        size="$(basename "$(dirname "$(dirname "$icon")")")"
        install -Dm644 "$icon" "$out/share/icons/hicolor/$size/apps/t3code-nightly.png"
      done

      mkdir -p "$out/share/applications"
      {
        echo '[Desktop Entry]'
        echo 'Name=T3 Code (Nightly)'
        echo 'Comment=Nightly desktop control surface for local coding agents'
        echo 'Exec=t3code-desktop %U'
        echo 'TryExec=t3code-desktop'
        echo 'Terminal=false'
        echo 'Type=Application'
        echo 'Icon=t3code-nightly'
        echo 'StartupWMClass=t3code'
        echo 'Categories=Development;'
        echo 'MimeType=x-scheme-handler/t3code;'
      } > "$out/share/applications/t3code-nightly.desktop"
    '';

    passthru = { inherit updateInfo; };
  }

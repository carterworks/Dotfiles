{
  pkgs,
  lib,
  hexSource,
}:

let
  pname = "hex";
  version = "3.9.1";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      asset = "hex-${version}-macos-arm64.zip";
      hash = "sha256-X/EhwUOHENhYMJBMzwxxALYHrL3KBychZuYjX/JQ4nc=";
    };
    x86_64-linux = {
      asset = "hex-${version}-linux-x64";
      hash = "sha256-yVSv36nMWW/lbEuM1PfEinJUT/YsRTwauFZpotiliJ4=";
    };
  };
  platformPackage = packageUtils.selectPlatformPackage pname platformPackages;

  src = packageUtils.fetchGitHubRelease {
    owner = "anomalyco";
    repo = "hex";
    inherit version;
    inherit (platformPackage) asset hash;
  };

  updateInfo = {
    source = "github-release";
    owner = "anomalyco";
    repo = "hex";
    tagPrefix = "v";
    flakeInput = "hex";
  };

  meta = {
    description = "Local-first voice dictation";
    homepage = "https://github.com/anomalyco/hex";
    license = lib.licenses.mit;
    mainProgram = "hex";
    platforms = builtins.attrNames platformPackages;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  alsaPluginDir = pkgs.symlinkJoin {
    name = "hex-alsa-plugins";
    paths = [
      "${pkgs.pipewire}/lib/alsa-lib"
      "${pkgs.alsa-plugins}/lib/alsa-lib"
    ];
  };

  # With module-rt the kernel kills Hex when it opens a sound device.
  pipewireClientConfig = pkgs.runCommand "hex-pipewire-client.conf" { } ''
    install -Dm644 ${pkgs.pipewire}/share/pipewire/client.conf $out/client.conf
    substituteInPlace $out/client.conf \
      --replace-fail '{ module.rt = !false }' '{ module.rt = false }'
  '';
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

    passthru = { inherit updateInfo; };

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/Applications" "$out/bin"
      unzip -q "$src" -d "$out/Applications" -x '*/._*'
      makeWrapper "$out/Applications/Hex.app/Contents/MacOS/hex" "$out/bin/hex"

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck

      test -x "$out/bin/hex"
      /usr/bin/codesign --verify --deep --strict "$out/Applications/Hex.app"

      runHook postInstallCheck
    '';
  }
else
  pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      src
      meta
      ;

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.autoAddDriverRunpath
      pkgs.makeWrapper
    ];
    buildInputs = [
      pkgs.alsa-lib
      pkgs.libxkbcommon
      pkgs.openssl
      pkgs.stdenv.cc.cc.lib
      pkgs.vulkan-loader
    ];
    runtimeDependencies = [ pkgs.vulkan-loader ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;

    passthru = { inherit updateInfo; };

    installPhase = ''
      runHook preInstall

      install -Dm755 $src $out/bin/hex
      install -Dm644 ${hexSource}/packaging/anomaly.hex.desktop \
        $out/share/applications/anomaly.hex.desktop
      substituteInPlace $out/share/applications/anomaly.hex.desktop \
        --replace-fail '@HEX_BIN@' "$out/bin/hex"
      mkdir -p $out/share/icons
      cp -R ${hexSource}/packaging/linux/icons/hicolor $out/share/icons/hicolor

      runHook postInstall
    '';

    postFixup = ''
      wrapProgram $out/bin/hex \
        --prefix PATH : ${
          lib.makeBinPath [
            pkgs.curl
            pkgs.wl-clipboard
            pkgs.wtype
          ]
        } \
        --set ALSA_PLUGIN_DIR ${alsaPluginDir} \
        --set PIPEWIRE_CONFIG_DIR ${pipewireClientConfig} \
        --set PIPEWIRE_CONFIG_NAME client.conf
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/hex" --version
      runHook postInstallCheck
    '';
  }

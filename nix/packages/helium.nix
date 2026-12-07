{
  pkgs,
  lib,
}:

let
  pname = "helium";
  version = "0.22.7.1";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  # Upstream publishes each platform from its own repository, and tags them
  # without a `v` prefix; both repos release the same version.
  platformPackages = {
    aarch64-darwin = {
      owner = "imputnet";
      repo = "helium-macos";
      asset = "helium_${version}_arm64-macos.dmg";
      hash = "sha256-pDy7HP1OiicCqQ/O826jcVn47X5FCg+Hcjuu5wHZ+YM=";
      requiredAsset = "_arm64-macos\\.dmg$";
    };
    x86_64-linux = {
      owner = "imputnet";
      repo = "helium-linux";
      asset = "helium-${version}-x86_64.AppImage";
      hash = "sha256-3j75w3LG5p3eQM7SW8eG/z0/HmMDjElBF4wHDYqscD8=";
      requiredAsset = "-x86_64\\.AppImage$";
    };
  };

  platform = packageUtils.selectPlatformPackage pname platformPackages;

  src = packageUtils.fetchGitHubRelease {
    inherit (platform)
      owner
      repo
      asset
      hash
      ;
    inherit version;
    tag = version;
  };

  meta = {
    description = "Privacy-first Chromium-based browser without distractions";
    homepage = "https://helium.computer";
    changelog = "https://github.com/imputnet/${platform.repo}/releases/tag/${version}";
    license = lib.licenses.gpl3Only;
    mainProgram = pname;
    platforms = builtins.attrNames platformPackages;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  # The updater reads the metadata of one platform, and both repos ship the
  # same release version.
  passthru.updateInfo = {
    source = "github-release";
    owner = "imputnet";
    repo = platform.repo;
    requiredAssets = [ platform.requiredAsset ];
  };
in
if pkgs.stdenv.hostPlatform.isDarwin then
  pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      src
      meta
      passthru
      ;

    nativeBuildInputs = [
      pkgs.undmg
      pkgs.makeWrapper
    ];

    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    # Keep the notarised bundle byte-identical so its signature stays valid.
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications" "$out/bin"
      cp -R "Helium.app" "$out/Applications/"
      makeWrapper "$out/Applications/Helium.app/Contents/MacOS/Helium" "$out/bin/helium"
      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      /usr/bin/codesign --verify --deep --strict "$out/Applications/Helium.app"
      runHook postInstallCheck
    '';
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
      passthru
      ;

    extraInstallCommands = ''
      install -Dm644 ${contents}/helium.png \
        $out/share/icons/hicolor/256x256/apps/helium.png
      install -Dm644 ${contents}/helium.desktop \
        $out/share/applications/helium.desktop
    '';
  }

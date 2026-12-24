{
  pkgs,
  lib,
}:

let
  pname = "t3code-cli";
  version = "0.1.18-nightly.20261224.6733";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      asset = "t3-${version}-darwin-arm64.tar.gz";
      hash = "sha256-ADxJZkJqbY8f6d0+mRg8VV7GyzoRw/BC95dkS+9nPOM=";
    };
    x86_64-linux = {
      asset = "t3-${version}-linux-x64.tar.gz";
      hash = "sha256-qAhtYUMRa34HBNDCPJi8oW5k/BE+s7W2OnLFbzFaK1s=";
    };
  };
in
packageUtils.mkPlatformBinary {
  inherit pname version platformPackages;

  src =
    platformPackage:
    packageUtils.fetchGitHubRelease {
      owner = "pingdotgg";
      repo = "t3code";
      inherit version;
      inherit (platformPackage) asset hash;
    };

  updateInfo = {
    source = "github-release";
    owner = "pingdotgg";
    repo = "t3code";
    channel = "nightly";
    tagPrefix = "v";
  };

  nativeBuildInputs = [
    pkgs.makeWrapper
  ]
  ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
    pkgs.patchelf
    pkgs.autoPatchelfHook
  ];
  buildInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
    pkgs.stdenv.cc.cc.lib
    pkgs.vulkan-loader
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  # Stripping breaks the embedded Node payload.
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/t3code" "$out/bin"
    tar -xzf "$src" --strip-components=1 -C "$out/lib/t3code"
    find "$out/lib/t3code/node_modules" -depth \( -name '*-musl' -o -name 'musl_*' \) -exec rm -rf {} +
    makeWrapper "$out/lib/t3code/t3" "$out/bin/t3"

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    test -x "$out/lib/t3code/t3"
    test -x "$out/bin/t3"
    "$out/bin/t3" --version

    runHook postInstallCheck
  '';

  meta = {
    description = "Command-line client for the T3 Code control surface";
    homepage = "https://t3.codes";
    changelog = "https://github.com/pingdotgg/t3code/releases/tag/v${version}";
    license = lib.licenses.mit;
    mainProgram = "t3";
  };
}

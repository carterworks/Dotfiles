{
  pkgs,
  lib,
}:

let
  pname = "fnox";
  version = "1.53.0";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-hKbzAX0CL50Csl2mPaYOhNd/wNrkzXN2d/BVeY/ksBo=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-wEygLrOk6g/wF7XsWvOHlDvmvVy82OYjRZcVRcsgWB0=";
    };
  };
in
packageUtils.mkPlatformBinary {
  inherit pname version platformPackages;

  src =
    platform:
    packageUtils.fetchGitHubRelease {
      owner = "jdx";
      repo = "fnox";
      inherit version;
      asset = "fnox-${platform.target}.tar.gz";
      inherit (platform) hash;
    };

  updateInfo = {
    source = "github-release";
    owner = "jdx";
    repo = "fnox";
    tagPrefix = "v";
    requiredAssets = [
      "^fnox-aarch64-apple-darwin\\.tar\\.gz$"
      "^fnox-x86_64-unknown-linux-musl\\.tar\\.gz$"
    ];
  };

  sourceRoot = ".";
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 fnox $out/bin/fnox
    runHook postInstall
  '';

  meta = {
    description = "Encrypted secret manager";
    homepage = "https://fnox.jdx.dev";
    license = lib.licenses.mit;
    mainProgram = "fnox";
  };
}

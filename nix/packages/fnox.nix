{
  pkgs,
  lib,
}:

let
  pname = "fnox";
  version = "1.58.0";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-TpwSk9bFkBByg5oUdZMlUdd8nGhGAqXJY9P3gaUT370=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-7eVY5cgFjEm0F1vZk4TSAFQ+4iN0ugyKo3bB6n/JL68=";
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

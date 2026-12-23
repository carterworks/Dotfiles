{
  pkgs,
  lib,
}:

let
  version = "0.70.0";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };
in
pkgs.stdenv.mkDerivation {
  pname = "solidcraft";
  inherit version;

  src = packageUtils.fetchGitHubRelease {
    owner = "tangency-labs";
    repo = "solidcraft";
    inherit version;
    asset = "solidcraft-${version}-linux-x86_64.tar.gz";
    hash = "sha256-Ve0qBZ9T2Erg6EyLlXKHi25tn5xuQ8iKJ6AIkIWTuno=";
  };

  nativeBuildInputs = [
    pkgs.autoPatchelfHook
    pkgs.makeWrapper
  ];
  buildInputs = [ pkgs.stdenv.cc.cc.lib ];

  runtimeDependencies = with pkgs; [
    dbus.lib
    libglvnd
    vulkan-loader
    wayland
    libx11
    libxcb
    libxcursor
    libxi
    libxkbcommon
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -R bin share "$out/"
    wrapProgram "$out/bin/solidcraft" --set-default SOLIDCRAFT_MANAGED_BY Nix
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/solidcraft-cli" --version | grep -F '${version}'
    runHook postInstallCheck
  '';

  passthru.updateInfo = {
    source = "github-release";
    owner = "tangency-labs";
    repo = "solidcraft";
    tagPrefix = "v";
    requiredAssets = [ "^solidcraft-[0-9.]+-linux-x86_64\\.tar\\.gz$" ];
  };

  meta = {
    description = "Parametric 3D CAD with constraint sketches and a feature timeline";
    homepage = "https://solidcraft.io";
    changelog = "https://github.com/tangency-labs/solidcraft/releases/tag/v${version}";
    license = with lib.licenses; [
      mit
      asl20
      unfreeRedistributable
    ];
    mainProgram = "solidcraft";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

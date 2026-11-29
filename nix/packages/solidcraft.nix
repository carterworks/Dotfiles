{
  pkgs,
  lib,
}:

let
  version = "0.52.0";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };
in
# The tarball rather than the AppImage: the AppImage's AppRun writes desktop
# entries and a ~/.local/bin/solidcraft-cli script that points into the store.
pkgs.stdenv.mkDerivation {
  pname = "solidcraft";
  inherit version;

  src = packageUtils.fetchGitHubRelease {
    owner = "tangency-labs";
    repo = "solidcraft";
    inherit version;
    asset = "solidcraft-${version}-linux-x86_64.tar.gz";
    hash = "sha256-bkdfcXeHCalUYJFG7WrWQEXHfKiRJKHl8o/wGB0R9JU=";
  };

  nativeBuildInputs = [
    pkgs.autoPatchelfHook
    pkgs.makeWrapper
  ];
  buildInputs = [ pkgs.stdenv.cc.cc.lib ];

  # The binaries link only glibc and libgcc and dlopen the rest, so
  # autoPatchelfHook cannot see these; it adds them to the RUNPATH instead.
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
    # Otherwise it offers to unpack each new release over the store copy.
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
      # The name, logo and icons are under the SolidCraft Brand Licence.
      unfreeRedistributable
    ];
    mainProgram = "solidcraft";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

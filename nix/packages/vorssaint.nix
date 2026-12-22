{
  pkgs,
  lib,
}:

let
  version = "3.4.7";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };
  src = packageUtils.fetchGitHubRelease {
    owner = "vorssaint";
    repo = "vorssaint-utils";
    inherit version;
    asset = "Vorssaint-${version}.dmg";
    hash = "sha256-28i7wtm61ArqSUMuh2JaIrnYI0i3fDNl6qHkEnGZBSM=";
  };
in
packageUtils.mkMacApp {
  pname = "vorssaint";
  inherit version src;
  app = "Vorssaint";

  passthru.updateInfo = {
    source = "github-release";
    owner = "vorssaint";
    repo = "vorssaint-utils";
    tagPrefix = "v";
  };

  meta = {
    description = "Free and open-source macOS menu bar toolkit";
    homepage = "https://github.com/vorssaint/vorssaint-utils";
    license = lib.licenses.gpl3Plus;
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

{ pkgs, lib }:

let
  version = "1.0.1-2429";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };
in
packageUtils.mkMacApp {
  pname = "rex-client";
  inherit version;

  src = pkgs.fetchurl {
    url = "https://blob.superlogical.com/public/rex-app/stable/Rex-${version}.dmg";
    hash = "sha256-5WWGNllGURn83C4hlQsKJSRF2Il62rI+CQrVJ9HIDKM=";
  };

  app = "Rex";
  commands = ''
    makeWrapper /usr/bin/open "$out/bin/rex-client" \
      --add-flags "-a \"$out/Applications/Rex.app\" --args"
  '';

  passthru.updateInfo = {
    source = "sparkle";
    url = "https://blob.superlogical.com/public/rex-app/stable/appcast.xml";
  };

  meta = {
    description = "Rex terminal multiplexer for macOS";
    homepage = "https://www.superlogical.com/rex";
    license = lib.licenses.unfree;
    platforms = lib.platforms.darwin;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "rex-client";
  };
}

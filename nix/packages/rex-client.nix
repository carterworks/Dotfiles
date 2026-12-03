{ pkgs, lib }:

let
  version = "1.0.0-2275";
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "rex-client";
  inherit version;

  src = pkgs.fetchurl {
    url = "https://blob.superlogical.com/public/rex-app/stable/Rex-${version}.dmg";
    hash = "sha256-bDkZ7sG1zKglqY/LvMSTadlmOuCRzz7IHbShTUCkbb0=";
  };

  nativeBuildInputs = [
    pkgs.undmg
    pkgs.makeWrapper
  ];
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # Preserve the signed bundle, including the embedded server and frameworks.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications" "$out/bin"
    cp -R "Rex.app" "$out/Applications/"
    makeWrapper /usr/bin/open "$out/bin/rex-client" \
      --add-flags "-a \"$out/Applications/Rex.app\" --args"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test -x "$out/Applications/Rex.app/Contents/MacOS/Rex"
    test -x "$out/bin/rex-client"
    /usr/bin/codesign --verify --deep --strict "$out/Applications/Rex.app"
    runHook postInstallCheck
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

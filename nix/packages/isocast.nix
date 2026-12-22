{
  pkgs,
  lib,
}:

let
  pname = "isocast";
  version = "0.0.13";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      asset = "Isocast-${version}-arm64.dmg";
      hash = "sha256-jHM2MoZhTu8SFkEPBQdY1Lk3qT7+s7xF2mkyXsc3Y4A=";
    };
    x86_64-linux = {
      asset = "isocast-linux-x86_64.tar.gz";
      hash = "sha256-zL4wCc/35lEbssxvDfIu6wkoSSas0bvT8x7KGVov228=";
    };
  };
  platform = packageUtils.selectPlatformPackage pname platformPackages;

  common = {
    inherit pname version;
    src = packageUtils.fetchGitHubRelease {
      owner = "anomalyco";
      repo = "isocast";
      inherit version;
      inherit (platform) asset hash;
    };
    passthru.updateInfo = {
      source = "github-release";
      owner = "anomalyco";
      repo = "isocast";
      tagPrefix = "v";
      requiredAssets = [
        "-arm64\\.dmg$"
        "^isocast-linux-x86_64\\.tar\\.gz$"
      ];
    };
    meta = {
      description = "Screen recorder and streamer that saves every source as its own file";
      homepage = "https://isocast.com";
      license = with lib.licenses; [
        mit
        asl20
      ];
      mainProgram = "isocast";
      platforms = builtins.attrNames platformPackages;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
in
if pkgs.stdenv.hostPlatform.isDarwin then
  packageUtils.mkMacApp (
    common
    // {
      app = "Isocast";
      commands = ''
        makeWrapper "$out/Applications/Isocast.app/Contents/MacOS/isocast" "$out/bin/isocast"
      '';
    }
  )
else
  pkgs.stdenv.mkDerivation (
    common
    // {
      nativeBuildInputs = [
        pkgs.autoPatchelfHook
        pkgs.wrapGAppsHook4
      ];
      buildInputs = with pkgs; [
        glib-networking
        gst_all_1.gst-libav
        gst_all_1.gst-plugins-bad
        gst_all_1.gst-plugins-base
        gst_all_1.gst-plugins-good
        gtk4
        openssl
        stdenv.cc.cc.lib
        webkitgtk_6_0
      ];
      runtimeDependencies = with pkgs; [
        fontconfig.lib
        libglvnd
        libx11
        libxcb
        libxcursor
        libxi
        libxkbcommon
        libxrandr
        pipewire
        vulkan-loader
        wayland
      ];
      dontStrip = true;

      installPhase = ''
        runHook preInstall
        mkdir -p "$out/bin" "$out/lib/isocast" "$out/share"
        cp isocast isocast-* isocastd "$out/lib/isocast/"
        cp ${lib.getLib pkgs.openh264}/lib/libopenh264.so "$out/lib/isocast/libopenh264.so.8"
        chmod u+w "$out/lib/isocast/libopenh264.so.8"
        patchelf --set-soname libopenh264.so.8 "$out/lib/isocast/libopenh264.so.8"
        ln -s "$out"/lib/isocast/isocast{,-ui} "$out/bin/"
        cp -R icons "$out/share/icons"
        install -Dm644 dev.isocast.Isocast.desktop -t "$out/share/applications"
        runHook postInstall
      '';

      preFixup = ''
        gappsWrapperArgs+=(
          --prefix PATH : ${lib.makeBinPath [ pkgs.gtk4 ]}
          --set-default ISOCAST_OPENH264 "$out/lib/isocast/libopenh264.so.8"
        )
      '';

      doInstallCheck = true;
      installCheckPhase = ''
        runHook preInstallCheck
        "$out/bin/isocast" --version | grep -F '${version}'
        runHook postInstallCheck
      '';
    }
  )

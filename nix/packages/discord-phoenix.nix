{
  pkgs,
  lib,
  patcherSource,
}:

let
  pname = "discord-phoenix";
  version = "2.0.101991";
in
pkgs.stdenv.mkDerivation {
  inherit pname version;

  src = pkgs.fetchurl {
    url = "https://development.dl2.discordapp.net/distro/phoenix/development/linux/x64/${version}/full.distro";
    hash = "sha256-n2HrJ7Zlss2yLXfChvYgQcGmA6N7Z4Vl5R6djZXx4UE=";
  };

  nativeBuildInputs = with pkgs; [
    autoPatchelfHook
    copyDesktopItems
    makeWrapper
    nodejs_24
  ];

  buildInputs = with pkgs; [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    libgbm
    libpulseaudio
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemdLibs
  ];

  # Phoenix dlopens these by soname, which autoPatchelfHook cannot see, and
  # logs "runtime libraries: missing soname=…" for any it cannot find.
  runtimeDependencies = map lib.getLib (
    with pkgs;
    [
      at-spi2-core
      cups
      fontconfig
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-base
      gst_all_1.gstreamer
      libgbm
      libglvnd
      libva
      nspr
      nss
      pipewire
      vulkan-loader
      wayland
    ]
  );

  dontUnpack = true;
  dontConfigure = true;

  # Enabling Experiments is best effort: when the patcher cannot find its
  # target it only warns, and the build carries on without it.
  buildPhase = ''
    runHook preBuild
    node ${patcherSource}/scripts/patchDesktop.ts --input "$src" --output phoenix
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/opt"
    cp -R phoenix "$out/opt/discord-phoenix"
    # GStreamer finds plugins only through this path, and Phoenix decodes video
    # and AAC through them.
    makeWrapper "$out/opt/discord-phoenix/bin/discord-phoenix" "$out/bin/discord-phoenix" \
      --prefix GST_PLUGIN_SYSTEM_PATH_1_0 : "${
        lib.makeSearchPath "lib/gstreamer-1.0" (
          with pkgs.gst_all_1;
          [
            gst-libav
            gst-plugins-bad
            gst-plugins-base
            gst-plugins-good
          ]
        )
      }"
    # The helper loads Cisco's OpenH264 from memory, which needs libstdc++ that
    # the helper itself does not link; without it H.264 decodes only in hardware.
    patchelf --add-needed libstdc++.so.6 "$out/opt/discord-phoenix/lib/discord-phoenix/discord-openh264-helper"
    runHook postInstall
  '';

  desktopItems = [
    (pkgs.makeDesktopItem {
      name = pname;
      desktopName = "Discord Phoenix";
      exec = "discord-phoenix";
      icon = "discord";
      startupWMClass = "com.discord.libdiscord";
      categories = [
        "Network"
        "InstantMessaging"
      ];
    })
  ];

  passthru.updateInfo = {
    source = "discord-manifest";
    url = "https://updates.discord.com/distributions/phoenix/manifests/latest?platform=linux&arch=x64&channel=development";
  };

  meta = {
    description = "Discord's native Phoenix desktop client, patched to open without tester access";
    homepage = "https://github.com/Vendicated/DiscordPhoenixPatcher";
    license = lib.licenses.unfree;
    mainProgram = "discord-phoenix";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

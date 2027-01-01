{
  pkgs,
  lib,
}:

let
  version = "0.1.39";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  clipboardLock = "$XDG_RUNTIME_DIR/switchblade-clipboard.lock";

  # Switchblade pastes 90 ms after starting wl-copy, which often pastes the previous clip.
  lockingWlCopy = pkgs.writeShellApplication {
    name = "wl-copy";
    runtimeInputs = [ pkgs.util-linux ];
    text = ''
      copy=(${lib.getExe' pkgs.wl-clipboard "wl-copy"} "$@")
      case "''${1:-}" in
        "" | --type | --sensitive) exec flock --shared --close "${clipboardLock}" "''${copy[@]}" ;;
        *) exec "''${copy[@]}" ;;
      esac
    '';
  };

  waitingWtype = pkgs.writeShellApplication {
    name = "wtype";
    runtimeInputs = [
      pkgs.hyprland
      pkgs.jq
      pkgs.util-linux
    ];
    text = ''
      if [[ "$*" == "-M ctrl -k v -m ctrl" ]]; then
        flock --timeout 1 "${clipboardLock}" true
        if hyprctl activewindow -j 2>/dev/null | jq -e '.class == "com.mitchellh.ghostty"' >/dev/null 2>&1; then
          set -- -M ctrl -M shift -k v -m shift -m ctrl
        fi
      fi
      exec ${lib.getExe pkgs.wtype} "$@"
    '';
  };

  toggleView = pkgs.writeShellApplication {
    name = "switchblade-toggle";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      if switchblade ctl status | jq -e --arg view "$1" '.data | .visible and .mode == $view' >/dev/null; then
        exec switchblade ctl hide
      fi
      exec switchblade "switchblade://mode/$1"
    '';
  };
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "switchblade";
  inherit version;

  src = packageUtils.fetchGitHubRelease {
    owner = "anomalyco";
    repo = "switchblade";
    asset = "switchblade-${version}-linux-x64.deb";
    inherit version;
    hash = "sha256-S0dh28Ydv+V2JtM5x24YB1uZtIDNq52fGR338LyS+cU=";
  };

  nativeBuildInputs = [
    pkgs.autoPatchelfHook
    pkgs.dpkg
    pkgs.makeWrapper
  ];
  buildInputs = [
    pkgs.cairo
    pkgs.fontconfig
    pkgs.freetype
    pkgs.harfbuzz
    pkgs.libpng
    pkgs.libxcb
    pkgs.libxkbcommon
    pkgs.stdenv.cc.cc.lib
    pkgs.wayland
  ];
  runtimeDependencies = [
    pkgs.dbus.lib
    pkgs.gdk-pixbuf
    pkgs.librsvg
    pkgs.vulkan-loader
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    cp -r usr/bin usr/share $out/
    ln -s ${lib.getExe toggleView} $out/bin/switchblade-toggle
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/switchblade \
      --set SWITCHBLADE_DISABLE_UPDATES 1 \
      --prefix PATH : ${
        lib.makeBinPath [
          lockingWlCopy
          waitingWtype
          pkgs.curl
          pkgs.glib
          pkgs.pulseaudio
          pkgs.wl-clipboard
        ]
      }
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/switchblade" --version
    runHook postInstallCheck
  '';

  passthru.updateInfo = {
    source = "github-release";
    owner = "anomalyco";
    repo = "switchblade";
    tagPrefix = "v";
  };

  meta = {
    description = "Keyboard launcher";
    homepage = "https://github.com/anomalyco/switchblade";
    license = lib.licenses.mit;
    mainProgram = "switchblade";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

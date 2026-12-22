{
  pkgs,
  lib,
}:

let
  pname = "baku";
  version = "0.7.5";
  packageUtils = import ../lib/package-utils.nix { inherit lib pkgs; };

  platformPackages = {
    aarch64-darwin = {
      asset = "darwin-arm64.tar.xz";
      hash = "sha256-bSeFFXk8tco5xZTW+mH7EcuFsTLBCxQu9YFY1wtFUq8=";
    };
    x86_64-linux = {
      asset = "linux-x64.tar.zst";
      hash = "sha256-b7J3694nwkVGRaY+aM6Tp6fn3oJ2bkyYzzW8WhmjKsU=";
    };
  };

  platform = packageUtils.selectPlatformPackage pname platformPackages;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
in
pkgs.stdenv.mkDerivation {
  inherit pname version;

  src = packageUtils.fetchGitHubRelease {
    owner = "anomalyco";
    repo = "baku";
    inherit version;
    asset = "baku-${version}-${platform.asset}";
    inherit (platform) hash;
  };

  nativeBuildInputs = lib.optionals isLinux [
    pkgs.autoPatchelfHook
    pkgs.zstd
  ];
  buildInputs = lib.optionals isLinux (
    with pkgs;
    [
      libglvnd
      libice
      libsm
      libx11
      libxt
      stdenv.cc.cc.lib
      vulkan-loader
    ]
  );

  # Optional Cycles and denoiser backends; each loads only where its vendor's
  # runtime is installed.
  autoPatchelfIgnoreMissingDeps = [
    "libamdhip64.so.*"
    "libcuda.so.1"
    "libze_loader.so.1"
  ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  # Keep the signed Mach-O files byte-identical so their signatures stay valid.
  dontFixup = isDarwin;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin" "$out/libexec/baku"
    cp -R . "$out/libexec/baku"
    ${lib.optionalString isLinux ''
      # The bundled Vulkan loader does not search NixOS's driver directory.
      # Nothing loads the bundled SDL3, which wants audio and X11 libraries.
      rm "$out/libexec/baku/lib/lib/"lib{SDL3,vulkan}.so*
    ''}
    # ba finds ba-daemon and Blender beside its own path, so it needs exec
    # rather than a symlink. Its self-update would put a second copy in
    # ~/.local/bin that shadows this one.
    cat > "$out/bin/ba" <<SCRIPT
    #!${pkgs.runtimeShell}
    for arg; do
      case "\$arg" in
        -*) ;;
        update)
          echo "ba: Nix manages this installation; update it with ./update in the dotfiles" >&2
          exit 2
          ;;
        *) break ;;
      esac
    done
    exec "$out/libexec/baku/bin/ba" "\$@"
    SCRIPT
    chmod +x "$out/bin/ba"

    # Upstream's skill tells agents to run the self-update blocked above. The
    # grep fails the build when upstream rewords it so the rewrite misses.
    mkdir -p "$out/share/agent-skills"
    cp -R skills/baku "$out/share/agent-skills/baku"
    sed -i '/^\*\*Updates (CLI only):\*\*/,/^Refresh this skill/c\Nix manages `ba` and this skill; do not run `ba update`.' \
      "$out/share/agent-skills/baku/SKILL.md"
    if grep -rE 'ba update (--|to)|`ba update` to|Refresh this skill' "$out/share/agent-skills/baku" \
      || ! grep -q '^Nix manages `ba`' "$out/share/agent-skills/baku/SKILL.md"; then
      echo "baku's SKILL.md no longer matches the rewrite" >&2
      exit 1
    fi

    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck

    export HOME="$TMPDIR"
    "$out/bin/ba" --version | grep -F '${version}'
    (! "$out/bin/ba" --pretty update 2>&1) | grep -F 'Nix manages this installation'

    runHook postInstallCheck
  '';

  passthru = {
    skillNames = [ "baku" ];
    updateInfo = {
      source = "github-release";
      owner = "anomalyco";
      repo = "baku";
      tagPrefix = "v";
      requiredAssets = map (platformPackage: "^baku-[0-9.]+-${lib.escapeRegex platformPackage.asset}$") (
        builtins.attrValues platformPackages
      );
    };
  };

  meta = {
    description = "Headless Blender for agents, scripted in JavaScript through a CLI and MCP server";
    homepage = "https://github.com/anomalyco/baku";
    changelog = "https://github.com/anomalyco/baku/releases/tag/v${version}";
    license = lib.licenses.gpl3Plus;
    mainProgram = "ba";
    platforms = builtins.attrNames platformPackages;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

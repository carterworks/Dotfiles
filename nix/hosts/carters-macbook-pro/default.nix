{
  config,
  inputs,
  lib,
  pkgs,
  self,
  ...
}:

let
  kubelogin = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "kubelogin";
    # 0.1.9: newer ones do not keep the Ethos device-code token and prompt on every call.
    version = "0.1.9";
    src = pkgs.fetchurl {
      url = "https://github.com/Azure/kubelogin/releases/download/v${version}/kubelogin-darwin-arm64.zip";
      hash = "sha256-lNmnm72mLKZWgiIN4mI6r/XM7MCe1rkT6E4Dd/7hBZw=";
    };
    nativeBuildInputs = [ pkgs.unzip ];
    sourceRoot = ".";
    installPhase = ''
      runHook preInstall
      install -Dm755 bin/darwin_arm64/kubelogin $out/bin/kubelogin
      runHook postInstall
    '';
  };
in
{
  imports = [
    ../../modules/common.nix
    inputs.home-manager.darwinModules.home-manager
    ../../modules/workstation.nix
    inputs.determinate.darwinModules.default
  ];

  home-manager.users.cmcbride =
    { config, lib, ... }:
    {
      imports = [ ../../modules/home/workstation.nix ];
      home.file.".config/rex/init.lua" = config.lib.dotfiles.link "rex/init.lua";
      home.file."Library/Application Support/Spaceman/config.toml" =
        config.lib.dotfiles.link "spaceman/config.toml";
      home.activation.spacemanMacosDefaults = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run /usr/bin/defaults -currentHost write -g com.apple.trackpad.threeFingerHorizSwipeGesture -int 0
        run /usr/bin/defaults -currentHost write -g com.apple.trackpad.fourFingerHorizSwipeGesture -int 2
        for id in 79 80 81 82; do
          run /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys \
            -dict-add "$id" '<dict><key>enabled</key><false/></dict>'
        done
        run /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
      '';
    };

  nixpkgs.hostPlatform = "aarch64-darwin";
  fonts.packages = [ pkgs.nerd-fonts.noto ];

  environment.systemPackages = with pkgs; [
    awscli2
    baku
    crypt
    github-copilot-cli
    hex
    kubectl
    kubelogin
    openspec
    python3
    rex-client
    stable-diffusion-cpp
    vault-bin
    vorssaint
  ];

  system.stateVersion = 6;

  ids.gids.nixbld = 30000;

  determinateNix = {
    enable = true;
    customSettings = {
      trusted-users = [
        "root"
        "@admin"
      ];
      inherit (config.nix.settings) substituters trusted-public-keys;
    };
    determinateNixd.garbageCollector.strategy = "automatic";
  };

  users.users.cmcbride = {
    name = "cmcbride";
    home = "/Users/cmcbride";
  };

  homebrew = {
    enable = true;
    onActivation.cleanup = "zap";
    brews = [ ];
    casks = [
      "bitwarden"
      "lunar"
      "podman-desktop"
      "zed"
    ];
  };

  programs.fish.enable = true;
  environment.shells = [ pkgs.bashInteractive ];

  system.primaryUser = "cmcbride";

  security.pam.services.sudo_local.touchIdAuth = true;

  system.defaults = {
    CustomUserPreferences."anomaly.hex".DisableUpdates = true;
    CustomUserPreferences."dev.isocast.release".SUEnableAutomaticChecks = false;
    CustomUserPreferences."net.imput.helium" = {
      SUEnableAutomaticChecks = false;
      SUAutomaticallyUpdate = false;
    };
    CustomUserPreferences."com.superlogical.rex" = {
      SUEnableAutomaticChecks = false;
      SUAutomaticallyUpdate = false;
      "Workspace.terminalFontPointSize" = 14.0;
      "Workspace.terminalStartupCommand" = lib.getExe pkgs.fish;
    };
    dock = {
      autohide = true;
      mineffect = "scale";
      minimize-to-application = true;
      orientation = "left";
      show-recents = true;
      show-process-indicators = true;
      tilesize = 40;
      magnification = true;
      largesize = 44;
    };
    finder = {
      AppleShowAllExtensions = false;
      ShowPathbar = true;
      _FXShowPosixPathInTitle = true;
    };
    loginwindow = {
      GuestEnabled = false;
      SHOWFULLNAME = true;
    };
    NSGlobalDomain = {
      AppleInterfaceStyle = null;
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      AppleShowScrollBars = "Always";
      NSStatusItemSelectionPadding = 8;
      NSStatusItemSpacing = 8;
      "com.apple.mouse.tapBehavior" = 1;
      "com.apple.swipescrolldirection" = false;
    };
    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
      TrackpadThreeFingerHorizSwipeGesture = 0;
      TrackpadFourFingerHorizSwipeGesture = 2;
    };
  };

  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToEscape = true;
  };
}

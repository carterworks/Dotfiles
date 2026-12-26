{ config, pkgs, ... }:

let
  steam = config.programs.steam.package;
  # Nothing is plugged into this port: it is Sunshine's HDR output, posing as the TV.
  streamOutput = "HDMI-A-1";
  streamEdid = pkgs.runCommand "sunshine-stream-edid" { } ''
    install -Dm444 ${./sony-tv.edid} "$out/lib/firmware/edid/sony-tv.bin"
  '';
  sunshine-display = pkgs.writeShellApplication {
    name = "sunshine-display";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
      hyprland
      socat
      util-linux
    ];
    runtimeEnv.SUNSHINE_DISPLAY_OUTPUT = streamOutput;
    text = builtins.readFile ./sunshine-display.sh;
  };
  sunshine-boost = pkgs.writeShellApplication {
    name = "sunshine-boost";
    runtimeInputs = with pkgs; [
      coreutils
      power-profiles-daemon
      procps
    ];
    text = builtins.readFile ./sunshine-boost.sh;
  };
  sunshine-steam-game = pkgs.writeShellApplication {
    name = "sunshine-steam-game";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.hyprland
      pkgs.jq
      pkgs.uwsm
      steam
    ];
    text = builtins.readFile ./sunshine-steam-game.sh;
  };
  sunshine-gamescope-steam = pkgs.writeShellApplication {
    name = "sunshine-gamescope-steam";
    runtimeInputs = [
      config.programs.gamescope.package
      pkgs.coreutils
      pkgs.procps
      pkgs.uwsm
      steam
    ];
    text = builtins.readFile ./sunshine-gamescope-steam.sh;
  };
  sunshine-steam-apps = pkgs.writeShellApplication {
    name = "sunshine-steam-apps";
    runtimeInputs = with pkgs; [
      imagemagick
      python3
      systemd
    ];
    text = ''exec python3 ${./sunshine-steam-apps.py} "$@"'';
  };
  sunshinePrepCmd = [
    {
      do = "${sunshine-display}/bin/sunshine-display start";
      undo = "${sunshine-display}/bin/sunshine-display stop";
    }
    {
      do = "${sunshine-boost}/bin/sunshine-boost start";
      undo = "${sunshine-boost}/bin/sunshine-boost stop";
    }
  ];
  gamescopeCover =
    pkgs.runCommand "sunshine-gamescope-cover.png" { nativeBuildInputs = [ pkgs.imagemagick ]; }
      ''
        magick ${config.services.sunshine.package}/assets/steam.png \
          -fill '#66c0f4' -draw 'rectangle 0,560 600,640' \
          -font ${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSans-Bold.ttf -pointsize 52 \
          -fill '#0e1a26' -gravity north -annotate +0+570 GAMESCOPE "$out"
      '';
  sunshineAppsTemplate = pkgs.writeText "sunshine-apps-template.json" (
    builtins.toJSON {
      env = { };
      apps = [
        {
          name = "Desktop";
          image-path = "desktop.png";
          prep-cmd = sunshinePrepCmd;
        }
        {
          name = "Steam Big Picture";
          detached = [ "${pkgs.uwsm}/bin/uwsm app -t service -- ${steam}/bin/steam steam://open/bigpicture" ];
          image-path = "steam.png";
          prep-cmd = sunshinePrepCmd ++ [
            {
              undo = "${pkgs.bash}/bin/bash -c \"sleep 3; ${pkgs.util-linux}/bin/setsid ${steam}/bin/steam steam://close/bigpicture\"";
            }
          ];
        }
        {
          name = "Steam Big Picture (gamescope)";
          cmd = "${sunshine-gamescope-steam}/bin/sunshine-gamescope-steam run";
          exit-timeout = 30;
          image-path = "${gamescopeCover}";
          prep-cmd = sunshinePrepCmd ++ [
            { undo = "${sunshine-gamescope-steam}/bin/sunshine-gamescope-steam restore"; }
          ];
        }
      ];
      game = {
        cmd = "${sunshine-steam-game}/bin/sunshine-steam-game @appid@";
        exit-timeout = 20;
        prep-cmd = sunshinePrepCmd;
      };
    }
  );
  sunshineApps = "${config.users.users.carter.home}/.config/sunshine/apps-generated.json";
  generateSunshineApps = "${sunshine-steam-apps}/bin/sunshine-steam-apps ${sunshineAppsTemplate} ${sunshineApps}";
in
{
  fonts.packages = [ pkgs.nerd-fonts.iosevka ];

  environment.systemPackages = with pkgs; [
    baku
    bambu-studio
    bibata-cursors
    crypt
    discord
    discord-phoenix
    dolphin-emu
    godot-mono
    heroic
    kdePackages.karousel
    makemkv
    papirus-icon-theme
    playerctl
    protonplus
    sgdboop
    ship-of-harkinian
    solidcraft
    stable-diffusion-cpp-vulkan
    sunshine-display
    sunshine-steam-apps
    systemd-lsp
    telegram-desktop
    trayscale
    vicinae
    wallust
    wl-clipboard
  ];

  environment.sessionVariables = {
    XCURSOR_THEME = "Bibata-Modern-Classic";
    XCURSOR_SIZE = "24";
  };

  services.desktopManager.plasma6 = {
    enable = true;
  };
  environment.plasma6.excludePackages = with pkgs.kdePackages; [
    konsole
    elisa
    kate
  ];

  xdg.portal = {
    enable = true;
    xdgOpenUsePortal = true;
    config = {
      common.default = [ "gtk" ];
      kde.default = [
        "kde"
        "gtk"
      ];
    };
    extraPortals = with pkgs; [
      kdePackages.xdg-desktop-portal-kde
      xdg-desktop-portal-gtk
    ];
  };

  services.displayManager = {
    defaultSession = "hyprland-uwsm";
    autoLogin.enable = true;
    autoLogin.user = "carter";
    plasma-login-manager.enable = true;
  };

  programs.dconf.profiles.user.databases = [
    {
      settings = {
        "org/gnome/desktop/interface" = {
          "color-scheme" = "prefer-light";
          "icon-theme" = "Papirus";
        };
      };
    }
  ];

  services.sunshine = {
    enable = true;
    openFirewall = true;
    settings.capture = "kms";
    capSysAdmin = true;
    settings.file_apps = sunshineApps;
  };

  hardware.display.edid.packages = [ streamEdid ];
  hardware.display.outputs.${streamOutput} = {
    edid = "sony-tv.bin";
    mode = "e";
  };

  systemd.user.services.sunshine-display-watch = {
    description = "Keep Sunshine's stream output lit only while no monitor is on";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${sunshine-display}/bin/sunshine-display watch";
      Restart = "always";
      RestartSec = 2;
    };
  };
  boot.kernelModules = [
    "sg"
    "uhid"
    "v4l2loopback"
  ];
  boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
  boot.extraModprobeConfig = "options v4l2loopback video_nr=10 exclusive_caps=1 card_label=\"Isocast Camera\"";

  systemd.user.services.sunshine.serviceConfig.ExecStartPre = [
    "-${sunshine-display}/bin/sunshine-display stop"
    "-${sunshine-boost}/bin/sunshine-boost stop"
    "-${generateSunshineApps}"
  ];

  systemd.user.services.sunshine-steam-apps = {
    description = "Add installed Steam games to Sunshine's app list";
    environment.SUNSHINE_SESSION_MARKER = "%S/sunshine-display/monitors.json";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${generateSunshineApps} --restart";
    };
  };
  systemd.user.paths.sunshine-steam-apps = {
    wantedBy = [ "default.target" ];
    pathConfig = {
      PathChanged = [
        "%h/.local/share/Steam/steamapps"
        "/games/steam/steamapps"
      ];
      Unit = "sunshine-steam-apps-changed.service";
    };
  };
  systemd.user.services.sunshine-steam-apps-changed = {
    description = "Schedule a refresh of Sunshine's app list";
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl --user restart sunshine-steam-apps.timer";
    };
  };
  systemd.user.timers.sunshine-steam-apps = {
    wantedBy = [ "timers.target" ];
    unitConfig.StartLimitIntervalSec = 0;
    timerConfig = {
      OnActiveSec = "5s";
      OnUnitActiveSec = "3min";
      AccuracySec = "1s";
    };
  };
}

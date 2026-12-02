{ pkgs, ... }:

let
  sunshine-display = pkgs.writeShellApplication {
    name = "sunshine-display";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      hyprland
      util-linux
    ];
    text = builtins.readFile ./sunshine-display.sh;
  };
  sunshinePrepCmd = [
    {
      do = "${sunshine-display}/bin/sunshine-display start";
      undo = "${sunshine-display}/bin/sunshine-display stop";
    }
  ];
in
{
  fonts.packages = [ pkgs.nerd-fonts.iosevka ];

  environment.systemPackages = with pkgs; [
    bambu-studio
    bibata-cursors
    discord
    dolphin-emu
    google-chrome
    heroic
    kdePackages.karousel
    papirus-icon-theme
    playerctl
    protonplus
    sgdboop
    ship-of-harkinian
    solidcraft
    # Vulkan is the Linux counterpart of the Mac's Metal build.
    stable-diffusion-cpp-vulkan
    sunshine-display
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
    # Wayland capture follows the headless output that sunshine-display
    # creates; KMS capture needs a connected monitor and CAP_SYS_ADMIN.
    settings.capture = "wlr";
    applications = {
      apps = [
        {
          name = "Desktop";
          image-path = "desktop.png";
          prep-cmd = sunshinePrepCmd;
        }
        {
          name = "Steam Big Picture";
          detached = [ "${pkgs.util-linux}/bin/setsid ${pkgs.steam}/bin/steam steam://open/bigpicture" ];
          image-path = "steam.png";
          prep-cmd = sunshinePrepCmd ++ [
            {
              # Sunshine unplugs its virtual gamepad as the session ends. A
              # close that lands at the same moment can leave Steam unable to
              # leave Big Picture until it restarts, so let the unplug settle.
              undo = "${pkgs.bash}/bin/bash -c \"sleep 3; ${pkgs.util-linux}/bin/setsid ${pkgs.steam}/bin/steam steam://close/bigpicture\"";
            }
          ];
        }
      ];
    };
  };

  # Restores the monitors if Sunshine stopped without running a session's undo.
  systemd.user.services.sunshine.serviceConfig.ExecStartPre = [
    "-${sunshine-display}/bin/sunshine-display stop"
  ];
}

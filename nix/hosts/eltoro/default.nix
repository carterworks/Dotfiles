{
  config,
  fleet,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  bot = inputs.eltoro.packages.x86_64-linux.default;
  secrets = lib.mapAttrs (_: secret: secret.path) config.dotfiles.fnox.secrets;
  home = config.users.users.hermes.home;
  hands = "/run/eltoro-hands/socket";
in
{
  imports = [
    ../../modules/nixos/common.nix
    ../../modules/nixos/rex.nix
    ../../modules/nixos/server.nix
    ../../modules/nixos/jellyfin-outside.nix
    ./egress.nix
  ];

  dotfiles.rex.user = "root";

  nixpkgs.hostPlatform = "x86_64-linux";

  nix.settings.auto-optimise-store = true;
  nix.gc.options = lib.mkForce "--delete-older-than 3d";
  services.journald.settings.Journal.SystemMaxUse = "200M";

  networking.hostName = "eltoro";
  i18n.defaultLocale = "en_US.UTF-8";

  programs.fish.enable = true;

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "prohibit-password";
    settings.AllowUsers = [ "root" ];
  };
  users.users.root.openssh.authorizedKeys.keys = [
    fleet.adminSshKey
  ];

  users.groups.hermes.gid = 993;
  users.users.hermes = {
    # Never renumber: the firewall rules match this uid.
    uid = 995;
    isSystemUser = true;
    group = "hermes";
    home = "/var/lib/hermes";
    createHome = true;
    shell = pkgs.bashInteractive;
  };

  users.groups.eltoro = { };
  users.users.eltoro = {
    isSystemUser = true;
    group = "eltoro";
    extraGroups = [ "hermes" ];
  };

  systemd.tmpfiles.rules = [
    "d ${home}/workspace 0750 hermes hermes -"
    "d ${home}/attachments 0750 hermes hermes 30d"
  ];

  security.sudo.enable = false;

  services.tailscale.enable = true;
  systemd.services.tailscaled.serviceConfig.ExecStartPost =
    # tailscaled makes its socket world-writable, which would let hermes undo its own network isolation.
    "+/run/current-system/sw/bin/chmod 0600 /run/tailscale/tailscaled.sock";
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
  };

  documentation.doc.enable = false;
  environment.systemPackages = with pkgs; [
    git
    ripgrep
    fd
    nodejs_24
    pnpm
    helix
    vim
    ffmpeg
    (python3.withPackages (ps: [ ps.pip ]))
    uv
    ipset
  ];

  systemd.services.eltoro-hands = {
    description = "El toro's shell and files";
    # The egress fence is the agent's security boundary: never let its shell run without it.
    requires = [ "firewall.service" ];
    after = [ "firewall.service" ];
    wantedBy = [ "multi-user.target" ];
    environment = {
      HOME = home;
      PATH = lib.mkForce "/run/wrappers/bin:/run/current-system/sw/bin";
      ELTORO_HANDS = hands;
      ELTORO_WORKSPACE = "${home}/workspace";
      ELTORO_ATTACHMENTS = "${home}/attachments";
    };
    serviceConfig = {
      ExecStartPre = "+${config.eltoro.egress.checkHooked}";
      ExecStart = "${bot}/bin/eltoro-hands";
      User = "hermes";
      Group = "hermes";
      RuntimeDirectory = "eltoro-hands";
      RuntimeDirectoryMode = "0750";
      UMask = "0002";
      CPUQuota = "150%";
      MemoryHigh = "1536M";
      MemoryMax = "2G";
      OOMPolicy = "continue";
      Restart = "always";
      RestartSec = "5s";
      NoNewPrivileges = true;
      ProtectSystem = "full";
      ProtectHome = true;
      InaccessiblePaths = [
        "/run/tailscale"
        # Hermes left the bot's keys in these.
        "-${home}/.hermes"
        "-${home}/.config/fnox"
      ];
    };
  };

  systemd.services.eltoro = {
    description = "El toro, the Discord bot";
    wants = [
      "network-online.target"
      "egress-allowlist.service"
      "eltoro-hands.service"
    ];
    after = [
      "network-online.target"
      "egress-allowlist.service"
      "eltoro-hands.service"
    ];
    wantedBy = [ "multi-user.target" ];
    environment = {
      DISCORD_GUILD_ID = "687730011297546295";
      ELTORO_OPEN_CHANNELS = "1548058922907082782";
      ELTORO_HANDS = hands;
      ELTORO_STATE = "/var/lib/eltoro/eltoro.sqlite";
    };
    serviceConfig = {
      ExecStart = "${bot}/bin/eltoro";
      EnvironmentFile = secrets.ELTORO_ENV;
      User = "eltoro";
      Group = "eltoro";
      StateDirectory = "eltoro";
      StateDirectoryMode = "0700";
      UMask = "0077";
      MemoryMax = "768M";
      Restart = "always";
      RestartSec = "5s";
      RestartSteps = 8;
      RestartMaxDelaySec = "5min";
      CapabilityBoundingSet = "";
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
    };
  };

  dotfiles.fnox.secrets = {
    ELTORO_ENV = {
      path = "/run/secrets/eltoro/env";
      requiredBy = [ "eltoro.service" ];
    };
    ELTORO_DEPLOY_KEY = {
      path = "/run/secrets/github/eltoro-deploy-key";
      requiredBy = [
        "multi-user.target"
        "nixos-upgrade.service"
      ];
    };
  };

  programs.ssh = {
    knownHosts."github.com".publicKey =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    extraConfig = ''
      Match host github.com localuser root
        IdentityFile ${secrets.ELTORO_DEPLOY_KEY}
    '';
  };

  system.stateVersion = "26.05";
}

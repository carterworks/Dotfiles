{
  config,
  fleet,
  lib,
  pkgs,
  ...
}:

let
  hermes = pkgs.hermes-agent;
  fnox = pkgs.fnox;
  fnoxCmd = "${fnox}/bin/fnox -c /var/lib/hermes/.hermes/fnox.toml exec --";

  hermesSettingsRepair = pkgs.writeShellScript "hermes-settings-repair" ''
    dir=/var/lib/hermes/.hermes
    if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
      exit 0
    fi
    if ! cd "$dir" || [ "$(pwd -P)" != "$dir" ] || [ "$(${pkgs.coreutils}/bin/stat -c %U .)" != hermes ]; then
      echo "hermes-settings-repair: $dir is not a real directory owned by hermes; refusing" >&2
      exit 1
    fi
    exec ${pkgs.python3.interpreter} -I -c '
    import os, pwd, stat
    hermes = pwd.getpwnam("hermes")
    for name in ("config.yaml", "SOUL.md"):
        try:
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_NOCTTY)
        except OSError:
            continue
        st = os.fstat(fd)
        if stat.S_ISREG(st.st_mode) and st.st_nlink == 1:
            os.fchown(fd, hermes.pw_uid, hermes.pw_gid)
        os.close(fd)
    '
  '';

  hermesService = lib.recursiveUpdate {
    # The egress fence is the agent's security boundary: never let a hermes unit run without it.
    requires = [ "firewall.service" ];
    after = [
      "network-online.target"
      "firewall.service"
    ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/var/lib/hermes/.hermes/config.yaml";
    environment = {
      HOME = "/var/lib/hermes";
      HERMES_HOME = "/var/lib/hermes/.hermes";
      PATH = lib.mkForce "/run/wrappers/bin:/run/current-system/sw/bin";
    };
    serviceConfig = {
      ExecStartPre = "+${config.eltoro.egress.checkHooked}";
      User = "hermes";
      Group = "hermes";
      Slice = "hermes.slice";
      WorkingDirectory = "/var/lib/hermes";
      RestartSec = "5s";
      NoNewPrivileges = true;
      ProtectSystem = "full";
      ProtectHome = true;
      ReadOnlyPaths = [
        "/var/lib/hermes/.hermes/fnox.toml"
        "/var/lib/hermes/.hermes/.env"
        "/var/lib/hermes/.hermes/auth.json"
      ];
      InaccessiblePaths = [ "/run/tailscale" ];
    };
  };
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

  dotfiles.jellyfinOutside.enable = true;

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

  systemd.tmpfiles.rules = [
    "z /var/lib/hermes/.hermes/config.yaml 0600 hermes hermes -"
    "z /var/lib/hermes/.hermes/SOUL.md 0600 hermes hermes -"
    "z /var/lib/hermes/.hermes/fnox.toml 0600 hermes hermes -"
    "z /var/lib/hermes/.hermes/auth.json 0600 hermes hermes -"
    "z /var/lib/hermes/.config/fnox/age.txt 0600 hermes hermes -"
    "z /var/lib/hermes/.hermes/.env 0640 root hermes -"
    "d /var/lib/hermes/workspace 0750 hermes hermes -"
  ];

  system.activationScripts.hermes-settings = {
    deps = [ "users" ];
    text = ''
      ${hermesSettingsRepair} ||
        echo "warning: hermes settings were not repaired; see above and inspect /var/lib/hermes/.hermes. The system switched regardless." >&2
    '';
  };

  systemd.services.hermes-settings-repair = {
    description = "Re-assert hermes ownership of mutable settings";
    after = [ "systemd-tmpfiles-setup.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = hermesSettingsRepair;
    };
  };

  systemd.timers.hermes-settings-repair = {
    description = "Periodically repair hermes settings ownership";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "60s";
      AccuracySec = "10s";
      Unit = "hermes-settings-repair.service";
    };
  };

  security.sudo.enable = false;

  services.tailscale.enable = true;
  systemd.services.tailscaled.serviceConfig.ExecStartPost =
    # tailscaled makes its socket world-writable, which would let hermes undo its own network isolation.
    "+/run/current-system/sw/bin/chmod 0600 /run/tailscale/tailscaled.sock";
  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
  };

  environment.systemPackages = with pkgs; [
    hermes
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
    fnox
    pkgs.age
    ipset
  ];

  systemd.slices.hermes = {
    description = "Hermes Agent resource cap";
    sliceConfig = {
      CPUQuota = "150%";
      MemoryHigh = "1536M";
      MemoryMax = "2G";
    };
  };

  systemd.services.hermes-gateway = hermesService {
    description = "Hermes Agent Gateway";
    environment = {
      MESSAGING_CWD = "/var/lib/hermes/workspace";
      # Safe only because the egress fence and the Proxmox firewall contain the agent.
      HERMES_YOLO_MODE = "1";
    };
    serviceConfig = {
      ExecStart = "${fnoxCmd} ${hermes}/bin/hermes gateway run --replace";
      Restart = "always";
    };
  };

  systemd.services.hermes-dashboard = hermesService {
    description = "Hermes Agent Web Dashboard";
    serviceConfig = {
      ExecStart = "${fnoxCmd} ${hermes}/bin/hermes dashboard --host 0.0.0.0 --port 9119 --no-open";
      Restart = "on-failure";
    };
  };

  system.stateVersion = "26.05";
}

{
  config,
  fleet,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  copypartyPort = 3210;
  immichPort = 2283;

  inherit (fleet) adminSshKey tailnetDomain;
  tunnelId = "56e33628-8005-4027-ae33-b55e7f0bd78b";
  truenas = fleet.lan.truenas;

  prostagmaDirectory = pkgs.writeTextDir "index.html" ''
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Prostagma services</title>
        <style>
          :root {
            color-scheme: light dark;
            font-family: system-ui, sans-serif;
          }

          body {
            margin: 2rem auto;
            max-width: 40rem;
            padding: 0 1rem;
          }

          li {
            margin-block: 0.5rem;
          }

          .status {
            align-items: center;
            display: inline-flex;
            font-size: 0.875rem;
            gap: 0.4rem;
          }

          .status::before {
            background: #888;
            border-radius: 50%;
            content: "";
            height: 0.65rem;
            width: 0.65rem;
          }

          .status[data-state="healthy"]::before {
            background: #22a447;
          }

          .status[data-state="unhealthy"]::before {
            background: #d33c32;
          }
        </style>
      </head>
      <body>
        <header>
          <h1>Prostagma services</h1>
        </header>
        <main>
          <nav aria-label="Prostagma services">
            <ul>
              <li><a href="https://audiobookshelf.${tailnetDomain}/audiobookshelf/">Audiobookshelf</a></li>
              <li><a href="https://backrest.${tailnetDomain}/">Backrest</a></li>
              <li><a href="https://bazarr.${tailnetDomain}/">Bazarr</a></li>
              <li><a href="https://beszel.${tailnetDomain}/">Beszel</a></li>
              <li><a href="http://prostagma.${tailnetDomain}:${toString copypartyPort}/">Copyparty</a></li>
              <li><a href="https://immich.${tailnetDomain}/">Immich</a></li>

              <li><a href="https://jellyfin.${tailnetDomain}/">Jellyfin</a></li>
              <li><a href="http://prostagma.${tailnetDomain}:32400/web/">Plex</a></li>
              <li><a href="https://podmaker.${tailnetDomain}/">PodMaker</a></li>
              <li><a href="https://prowlarr.${tailnetDomain}/">Prowlarr</a></li>
              <li><a href="https://qbittorrent.${tailnetDomain}/">qBittorrent</a></li>
              <li><a href="https://radarr.${tailnetDomain}/">Radarr</a></li>
              <li><a href="https://sonarr.${tailnetDomain}/">Sonarr</a></li>

            </ul>
          </nav>

          <section aria-labelledby="api-health-heading">
            <h2 id="api-health-heading">API health</h2>
            <ul>
              <li>
                Immich Machine Learning:
                <output class="status" data-health-url="/health/immich-ml" data-state="checking" aria-live="polite">Checking…</output>
              </li>

            </ul>
          </section>
        </main>
        <script>
          const checks = document.querySelectorAll("[data-health-url]");

          async function checkHealth(status) {
            const controller = new AbortController();
            const timeout = setTimeout(() => controller.abort(), 5000);

            status.dataset.state = "checking";
            status.textContent = "Checking…";

            try {
              const response = await fetch(status.dataset.healthUrl, {
                cache: "no-store",
                signal: controller.signal,
              });

              if (!response.ok) {
                throw new Error("Health check returned " + response.status);
              }

              status.dataset.state = "healthy";
              status.textContent = "Healthy";
            } catch (error) {
              status.dataset.state = "unhealthy";
              status.textContent = "Unavailable";
            } finally {
              clearTimeout(timeout);
            }
          }

          function checkAll() {
            checks.forEach(checkHealth);
          }

          checkAll();
          setInterval(checkAll, 30000);
        </script>
      </body>
    </html>
  '';

  prostagmaSiteConfig = ''
    bind 127.0.0.1 ::1

    handle /health/immich-ml {
      rewrite * /ping
      reverse_proxy 127.0.0.1:3003
    }

    handle {
      root * ${prostagmaDirectory}
      file_server
    }
  '';
in
{
  imports = [
    ../../modules/nixos/common.nix
    ../../modules/nixos/rex.nix
    ../../modules/nixos/server.nix
    ../../modules/nixos/secrets.nix
    inputs.copyparty.nixosModules.default
    ./hardware.nix
    ./app-storage.nix
    ./beszel.nix
    ./binary-cache.nix
    ./jellyfin.nix
    ./podmaker.nix
    ./media-apps.nix
    ./sso.nix
    ./tv-screensaver.nix
  ];

  # prostagma is a tagged node: Rex's tailnet admission would admit nobody, or everybody.
  dotfiles.rex.tailnet = false;

  home-manager.users.carter = ./home.nix;

  nix.settings = {
    auto-optimise-store = true;
    sandbox = false;
    min-free = 5 * 1024 * 1024 * 1024;
    max-free = 10 * 1024 * 1024 * 1024;
  };

  systemd.services.nix-gc.preStart = ''
    ${pkgs.nix}/bin/nix-env -p /nix/var/nix/profiles/system --delete-generations +3
  '';

  services.journald.settings.Journal = {
    SystemMaxUse = "1G";
    SystemKeepFree = "5G";
  };

  proxmoxLXC = {
    manageNetwork = false;
    privileged = true;
  };

  virtualisation.docker = {
    autoPrune = {
      enable = true;
      dates = "weekly";
      flags = [ "--filter=until=168h" ];
    };
    daemon.settings = {
      "data-root" = "/srv/apps/docker";
    };
  };

  boot.supportedFilesystems = [ "nfs" ];

  environment.systemPackages = [
    pkgs.cfssl
    pkgs.cloudflared
    pkgs.copyparty
  ];

  networking.hostName = "prostagma";
  networking.firewall.allowedTCPPorts = [
    copypartyPort
    immichPort
  ];

  # Never write under /mnt/truenas (root-squashed, no POSIX ACLs): one failure aborts activation with units stopped.
  systemd.tmpfiles.rules = [
    "d /mnt/truenas 0755 root root -"
    "d /mnt/truenas/media-direct 0755 root root -"
    "d /mnt/truenas/syncthing-root 0755 root root -"
    "d /mnt/truenas/syncthing-root/media 0755 root root -"
    # Root only: every home on TrueNAS is mounted below this for Backrest.
    "d /mnt/truenas/private 0700 root root -"
    "d /srv/apps/immich-cache 0750 immich apps -"

    "d /mnt/truenas/media - - - -"
    "e /mnt/truenas/media-direct/tvshows - - - -"
    "e /mnt/truenas/media-direct/movies - - - -"
    "e /mnt/truenas/media-direct/comics - - - -"
    "e /mnt/truenas/media-direct/audiobooks - - - -"
    "e /mnt/truenas/syncthing-root/media/games - - - -"
    "e /mnt/truenas/syncthing-root/media/ebooks - - - -"
    "e /mnt/truenas/private/users - - - -"
    "e /mnt/truenas/vm-data - - - -"
    "d /mnt/truenas/vm-data/jellyfin - - - -"
    "e /mnt/truenas/photos - - - -"
    "e /mnt/truenas/immich - - - -"
  ];

  systemd.services.systemd-tmpfiles-clean.serviceConfig.ExecStart = [
    ""
    "${config.systemd.package}/bin/systemd-tmpfiles --clean --exclude-prefix=/mnt/truenas"
  ];

  fileSystems = {
    "/mnt/truenas/private/users" = {
      device = "${truenas}:/mnt/reservoir/users";
      fsType = "nfs";
      options = [
        "ro"
        "_netdev"
        "nofail"
        "x-systemd.mount-timeout=30s"
      ];
    };
  }
  //
    lib.mapAttrs
      (_: export: {
        device = "${truenas}:/mnt/${export}";
        fsType = "nfs";
        options = [
          "_netdev"
          "nofail"
          "x-systemd.mount-timeout=30s"
        ];
      })
      {
        "/mnt/truenas/media" = "reservoir/media";
        "/mnt/truenas/vm-data" = "river-rapid/vm-data";
        "/mnt/truenas/media-direct/tvshows" = "reservoir/media/tvshows";
        "/mnt/truenas/media-direct/movies" = "reservoir/media/movies";
        "/mnt/truenas/media-direct/comics" = "reservoir/media/comics";
        "/mnt/truenas/media-direct/audiobooks" = "reservoir/media/audiobooks";
        "/mnt/truenas/syncthing-root/media/games" = "reservoir/media/games";
        "/mnt/truenas/syncthing-root/media/ebooks" = "reservoir/media/ebooks";
        "/mnt/truenas/photos" = "reservoir/media/photos";
        "/mnt/truenas/immich" = "reservoir/media/photos/immich";
      };

  services.fstrim.enable = false;
  services.dbus.implementation = "dbus";

  programs.nix-ld.enable = true;

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      KbdInteractiveAuthentication = false;
      PasswordAuthentication = false;
      PermitEmptyPasswords = "no";
      PermitRootLogin = "prohibit-password";
      # The Rex iOS app needs hmac-sha2-256, which NixOS leaves out.
      Macs = [
        "hmac-sha2-512-etm@openssh.com"
        "hmac-sha2-256-etm@openssh.com"
        "umac-128-etm@openssh.com"
        "hmac-sha2-256"
      ];
    };
  };

  services.tailscale = {
    enable = true;
    useRoutingFeatures = "both";
    extraSetFlags = [ "--operator=carter" ];
  };

  services.caddy = {
    enable = true;
    virtualHosts = {
      "http://prostagma.localhost".extraConfig = prostagmaSiteConfig;
      "http://prostagma.${tailnetDomain}".extraConfig = prostagmaSiteConfig;
    };
  };

  systemd.services.tailscale-services = {
    description = "Configure Tailscale Services for prostagma apps";
    after = [
      "caddy.service"
      "tailscaled.service"
    ];
    requires = [
      "caddy.service"
      "tailscaled.service"
    ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };

    # Gated apps go to Caddy on :80, which asks Authelia; pointing Serve at the app itself bypasses the login.
    script = ''
      tailscale=${pkgs.tailscale}/bin/tailscale

      "$tailscale" serve reset
      "$tailscale" serve --bg --https=443 http://127.0.0.1:80
      "$tailscale" serve --service=svc:jellyfin --https=443 http://127.0.0.1:8096
      "$tailscale" serve --service=svc:immich --https=443 http://127.0.0.1:${toString immichPort}
      "$tailscale" serve --service=svc:bazarr --https=443 http://127.0.0.1:80
      "$tailscale" serve --service=svc:qbittorrent --https=443 http://127.0.0.1:80
      "$tailscale" serve --service=svc:sonarr --https=443 http://127.0.0.1:80
      "$tailscale" serve --service=svc:radarr --https=443 http://127.0.0.1:80
      "$tailscale" serve --service=svc:prowlarr --https=443 http://127.0.0.1:80

      "$tailscale" serve --service=svc:audiobookshelf --https=443 http://127.0.0.1:13378

      "$tailscale" serve --bg --https=8443 http://127.0.0.1:9091

      "$tailscale" serve --service=svc:authelia --https=443 http://127.0.0.1:9091

      "$tailscale" serve --service=svc:backrest --https=443 http://127.0.0.1:80

      "$tailscale" serve --service=svc:podmaker --https=443 http://127.0.0.1:80

      "$tailscale" serve --service=svc:beszel --https=443 http://127.0.0.1:80

    '';
  };

  services.postgresql = {
    package = pkgs.postgresql_18;
    dataDir = "/srv/apps/postgresql/18";
  };
  systemd.services.postgresql = {
    after = [ "prostagma-app-storage.service" ];
    requires = [ "prostagma-app-storage.service" ];
    unitConfig.RequiresMountsFor = [ "/srv/apps/postgresql/18" ];
  };

  services.immich = {
    enable = true;
    # Temporary: 127.0.0.1 again, and no firewall port, once the Mac is back on the tailnet.
    host = "0.0.0.0";
    port = immichPort;
    mediaLocation = "/mnt/truenas/immich";
    group = "apps";
    accelerationDevices = [ "/dev/dri/renderD128" ];
    machine-learning.environment = {
      MACHINE_LEARNING_CACHE_FOLDER = lib.mkForce "/srv/apps/immich-cache";
      XDG_CACHE_HOME = lib.mkForce "/srv/apps/immich-cache";
      MPLCONFIGDIR = lib.mkForce "/srv/apps/immich-cache/matplotlib";
    };
  };
  systemd.services.immich-machine-learning = {
    after = [ "prostagma-app-storage.service" ];
    requires = [ "prostagma-app-storage.service" ];
    unitConfig.RequiresMountsFor = [ "/srv/apps/immich-cache" ];
  };
  systemd.services.immich-server.unitConfig.RequiresMountsFor = [ "/mnt/truenas/immich" ];

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
      intel-compute-runtime
    ];
  };

  services.plex = {
    enable = true;
    openFirewall = true;
    user = "apps";
    group = "apps";
    dataDir = "/mnt/truenas/vm-data/plex/config";
    accelerationDevices = [ "/dev/dri/renderD128" ];
  };
  systemd.services.plex.unitConfig.RequiresMountsFor = [ "/mnt/truenas/vm-data/plex/config" ];

  services.cloudflared = {
    enable = true;
    tunnels.${tunnelId} = {
      credentialsFile = config.dotfiles.fnox.secrets.CLOUDFLARED_TUNNEL_CREDENTIALS.path;
      ingress."files.cartermcbri.de" = "http://127.0.0.1:${toString copypartyPort}";
      default = "http_status:404";
    };
  };
  dotfiles.fnox.secrets.CLOUDFLARED_TUNNEL_CREDENTIALS = {
    path = "/run/secrets/cloudflared/${tunnelId}.json";
    mode = "0600";
    requiredBy = [ "cloudflared-tunnel-${tunnelId}.service" ];
  };

  services.copyparty = {
    enable = true;
    user = "apps";
    group = "apps";
    settings = {
      i = "0.0.0.0";
      p = [ copypartyPort ];
      s = true;
      nih = true;
      vague-403 = true;
      no-dav = true;
      opds = true;
      xff-hdr = "cf-connecting-ip";
      rproxy = 1;
      xff-src = [
        "127.0.0.1/32"
        "::1/128"
      ];
    };
    accounts = with config.dotfiles.fnox.secrets; {
      alex.passwordFile = COPYPARTY_ALEX_PASSWORD.path;
      haley.passwordFile = COPYPARTY_HALEY_PASSWORD.path;
      taylor.passwordFile = COPYPARTY_TAYLOR_PASSWORD.path;
      carter.passwordFile = COPYPARTY_CARTER_PASSWORD.path;
    };
    groups = {
      family = [
        "haley"
        "alex"
        "taylor"
      ];
      admins = [ "carter" ];
    };
    volumes = {
      "/media" = {
        path = "/mnt/truenas/media";
        access = {
          r = [ "@family" ];
          A = [ "@admins" ];
        };
      };
    };
  };
  systemd.services.copyparty.unitConfig.RequiresMountsFor = [
    "/mnt/truenas/media"
  ];
  dotfiles.fnox.secrets.COPYPARTY_ALEX_PASSWORD = {
    path = "/run/secrets/copyparty/alex_password";
    mode = "0644";
    requiredBy = [ "copyparty.service" ];
  };
  dotfiles.fnox.secrets.COPYPARTY_CARTER_PASSWORD = {
    path = "/run/secrets/copyparty/carter_password";
    group = "apps";
    mode = "0640";
    requiredBy = [ "copyparty.service" ];
  };
  dotfiles.fnox.secrets.COPYPARTY_HALEY_PASSWORD = {
    path = "/run/secrets/copyparty/haley_password";
    group = "apps";
    mode = "0640";
    requiredBy = [ "copyparty.service" ];
  };
  dotfiles.fnox.secrets.COPYPARTY_TAYLOR_PASSWORD = {
    path = "/run/secrets/copyparty/taylor_password";
    group = "apps";
    mode = "0640";
    requiredBy = [ "copyparty.service" ];
  };

  users.groups.video.gid = lib.mkForce 44;
  users.groups.render.gid = lib.mkForce 993;
  users.groups.apps.gid = lib.mkForce fleet.nasIds.apps;
  users.groups.media.gid = lib.mkForce fleet.nasIds.media;

  users.users.apps = {
    isSystemUser = true;
    uid = fleet.nasIds.apps;
    group = "apps";
    extraGroups = [
      "video"
      "render"
      "media"
    ];
  };

  users.users.carter = {
    isNormalUser = true;
    linger = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "${adminSshKey} carter@bitwarden"
    ];
  };

  security.sudo.extraRules = [
    {
      users = [ "carter" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  users.users.immich = {
    # Never renumber: Immich's photos on NFS are owned by this uid.
    uid = 996;
    extraGroups = [
      "video"
      "render"
      "media"
    ];
  };

  system.stateVersion = "25.11";
}

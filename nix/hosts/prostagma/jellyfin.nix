# Jellyfin, reachable on the tailnet through Tailscale Serve and from the
# internet through Caddy on the LAN address, to which the router forwards 443
# (docs/jellyfin.md).
{
  config,
  fleet,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dotfiles.jellyfin;
  jellyfin = config.services.jellyfin;
  domain = "jellyfin.cartermcbri.de";
  port = 8096;
  dataDir = "/mnt/truenas/vm-data/jellyfin";
  accessLog = "${config.services.caddy.logDir}/access-jellyfin.log";

  # The only media Jellyfin sees, read-only. A library added in the dashboard
  # needs its folder here as well.
  libraryDirs = map (name: "/mnt/truenas/media/${name}") [
    "audiobooks"
    "comics"
    "ebooks"
    "movies"
    "music"
    "tvshows"
  ];

  # Clients Jellyfin treats as at home: the LAN and the tailnet. Admins are
  # allowed in from these only, so they must never include an address the
  # internet can arrive from.
  localSubnets = [
    "192.168.4.0/22"
    "100.64.0.0/10"
    "fd7a:115c:a1e0::/48"
  ];

  # Jellyfin rewrites its XML on every save, so these are put back before each
  # start; a change made in the dashboard lasts until the next restart.
  enforceSettings = pkgs.writeShellScript "jellyfin-enforce-settings" ''
    set -euo pipefail
    xml=${lib.getExe pkgs.xmlstarlet}

    network=${jellyfin.configDir}/network.xml
    if [[ ! -e $network ]]; then
      printf '%s\n' '<?xml version="1.0" encoding="utf-8"?>' \
        '<NetworkConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" />' \
        > "$network"
    fi
    # The forwarded client address is believed only from Caddy and Serve, both
    # on loopback; without it every request looks local.
    args=()
    setList() {
      local name=$1
      shift
      args+=(-d "/NetworkConfiguration/$name" -s /NetworkConfiguration -t elem -n "$name")
      for value; do
        args+=(-s "/NetworkConfiguration/$name" -t elem -n string -v "$value")
      done
    }
    setList KnownProxies 127.0.0.1 ::1
    setList LocalNetworkSubnets ${lib.escapeShellArgs localSubnets}
    args+=(-d /NetworkConfiguration/EnableRemoteAccess -s /NetworkConfiguration -t elem -n EnableRemoteAccess -v true)
    "$xml" ed -L "''${args[@]}" "$network"

    # The media is read-only to Jellyfin, so it keeps what it would write next
    # to the media in its own directory instead.
    for options in ${dataDir}/root/default/*/options.xml; do
      [[ -e $options ]] || continue
      args=()
      for name in SaveLocalMetadata SaveSubtitlesWithMedia SaveLyricsWithMedia SaveTrickplayWithMedia; do
        args+=(-d "/LibraryOptions/$name" -s /LibraryOptions -t elem -n "$name" -v false)
      done
      "$xml" ed -L "''${args[@]}" "$options"
    done
  '';

  # Jellyfin and the FFmpeg it runs may open connections to the internet over
  # IPv4 and to the local resolver only, so a compromise cannot reach the LAN,
  # the tailnet, the containers or the loopback services that leave login to
  # Caddy. Name lookups go through resolved's socket, not these. Replies
  # to connections made to Jellyfin are not new, so its clients are unaffected.
  # A cgroup match only covers the cgroup that existed when it was added, which
  # is why each start replaces the rules.
  egressRules = pkgs.writeShellScript "jellyfin-egress-rules" ''
    set -eu
    iptables=${config.networking.firewall.package}/bin/iptables
    ip6tables=${config.networking.firewall.package}/bin/ip6tables
    match=(-m cgroup --path system.slice/jellyfin.service -m conntrack --ctstate NEW)

    for ipt in "$iptables" "$ip6tables"; do
      "$ipt" -N jellyfin-egress 2>/dev/null || "$ipt" -F jellyfin-egress
      "$ipt" -C OUTPUT -j jellyfin-egress 2>/dev/null || "$ipt" -I OUTPUT -j jellyfin-egress
    done

    for proto in udp tcp; do
      "$iptables" -A jellyfin-egress "''${match[@]}" -d 127.0.0.53 -p "$proto" --dport 53 -j RETURN
    done
    for net in 127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16; do
      "$iptables" -A jellyfin-egress "''${match[@]}" -d "$net" -j REJECT
    done
    # The LAN's IPv6 prefix is the router's to choose, so none is allowed.
    "$ip6tables" -A jellyfin-egress "''${match[@]}" -j REJECT
  '';
in
{
  imports = [ ./caddy-logs.nix ];

  options.dotfiles.jellyfin.lanInterface = lib.mkOption {
    type = lib.types.str;
    default = "eth0";
    description = "Interface with the LAN address, where the router's forward of 443 arrives.";
  };

  config = {
    services.jellyfin = {
      enable = true;
      # Jellyfin 12 has no bind-address option, so it listens on 0.0.0.0; the
      # firewall keeps the port closed, so only Caddy and Serve reach it.
      user = "apps";
      group = "apps";
      inherit dataDir;
      cacheDir = "${dataDir}/cache";
      hardwareAcceleration = {
        enable = true;
        type = "qsv";
        device = "/dev/dri/renderD128";
      };
      # Transcoding options below were applied via forceEncodingConfig once;
      # Jellyfin 12 rewrites encoding.xml on every start, so with the flag left
      # on it churns out a new backup file on each restart. The settings also
      # re-apply on fresh installs because the module seeds encoding.xml from
      # these options; after that the dashboard owns the file.
      transcoding = {
        hardwareDecodingCodecs = {
          h264 = true;
          hevc = true;
          mpeg2 = true;
          vc1 = true;
          vp8 = true;
          vp9 = true;
          av1 = true;
          hevc10bit = true;
        };
        enableHardwareEncoding = true;
        hardwareEncodingCodecs.hevc = true;
        enableIntelLowPowerEncoding = true;
      };
    };

    systemd.services.jellyfin = {
      after = [ "jellyfin-dirs.service" ];
      requires = [ "jellyfin-dirs.service" ];
      unitConfig.RequiresMountsFor = [ dataDir ] ++ libraryDirs;
      # Jellyfin runs as apps, which can write every media share, the photos
      # and every app's data, and read the containers' settings in /srv, so it
      # sees only its own directory and, read-only, its libraries.
      serviceConfig = {
        ProtectSystem = lib.mkForce "strict";
        ProtectHome = true;
        PrivateTmp = lib.mkForce true;
        TemporaryFileSystem = [
          "/mnt/truenas:ro"
          "/srv:ro"
          "/var/lib:ro"
          "/var/cache:ro"
        ];
        # Other services' state and sockets that apps can read or connect to:
        # copyparty's config holds its account passwords in plain text, and
        # tailscaled's socket dials tailnet peers on the caller's behalf,
        # around the egress rules, which see IP traffic only.
        InaccessiblePaths = map (path: "-${path}") [
          "/run/beszel-hub"
          "/run/copyparty"
          "/run/immich"
          "/run/postgresql"
          "/run/rpcbind.sock"
          "/run/ssh-unix-local"
          "/run/tailscale"
        ];
        # Plex and copyparty also run as apps, so a shared process table would
        # let Jellyfin signal them.
        PrivatePIDs = true;
        BindPaths = [ dataDir ];
        BindReadOnlyPaths = libraryDirs;
        ExecStartPre = [
          "+${egressRules}"
          "${enforceSettings}"
        ];
      };
    };
    # The module's tmpfiles rules run before the NFS mounts are up at boot, and
    # the service's WorkingDirectory must exist before preStart runs, so create
    # the data directories in a dedicated oneshot (same reason plex does).
    systemd.services.jellyfin-dirs = {
      description = "Create Jellyfin data directories on NFS storage";
      unitConfig.RequiresMountsFor = [ "/mnt/truenas/vm-data" ];
      # The vm-data NFS export root-squashes, but the parent directory is
      # group-writable by apps, so create the directories as that user.
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "apps";
        Group = "apps";
      };
      script = ''
        install -d -m 0700 \
          ${dataDir}/config \
          ${dataDir}/log \
          ${dataDir}/cache
      '';
    };

    # The router forwards only 443, so certificates come through the TLS-ALPN
    # challenge on that port, and nothing listens for plain HTTP.
    services.caddy.enable = true;
    # The LAN address comes from DHCP, and Caddy exits for good, every site
    # with it, if it starts before the address is there.
    boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;
    services.caddy.globalConfig = ''
      auto_https disable_redirects
      cert_issuer acme {
        disable_http_challenge
      }
    '';
    services.caddy.virtualHosts.${domain} = {
      extraConfig = ''
        bind ${fleet.lan.prostagma}

        header {
          Strict-Transport-Security "max-age=31536000"
          X-Content-Type-Options nosniff
          Referrer-Policy same-origin
        }

        # Jellyfin's routes ignore case. Matchers see the decoded, cleaned
        # path, so no spelling of these gets past them.
        @metrics path_regexp (?i)^/metrics
        respond @metrics 404

        # Marks logins in the access log for fail2ban.
        @login {
          method POST
          path_regexp (?i)^/users/(authenticatebyname|[^/]+/authenticate)/?$
        }
        log_append @login jellyfin_login 1

        reverse_proxy 127.0.0.1:${toString port}
      '';
      # Clients send their access token in a header or an api_key query
      # parameter, so the log keeps neither; fail2ban reads it.
      logFormat = ''
        output file ${accessLog}
        format filter {
          wrap json {
            time_format iso8601
          }
          request>headers delete
          resp_headers delete
          request>uri regexp \?.*$ ""
        }
      '';
    };
    networking.firewall.interfaces.${cfg.lanInterface}.allowedTCPPorts = [ 443 ];
    # fail2ban refuses to start at all while a jail's log file is missing.
    systemd.tmpfiles.rules = [ "f ${accessLog} 0640 caddy caddy -" ];

    # Caddy JSON-escapes every value a client sends, so a quote preceded by
    # nothing but a colon only ever comes from Caddy itself: none of the
    # anchors below can be forged, and client_ip is the one Caddy saw. The URI
    # as logged is the client's spelling, which is why logins are marked by
    # the matcher above instead.
    services.fail2ban = {
      enable = true;
      ignoreIP = localSubnets;
      bantime = "1h";
      bantime-increment.enable = true;
      jails.jellyfin = {
        # 401 is a wrong password; 403 an account refused from the internet,
        # such as an admin's.
        filter.Definition.failregex = ''"client_ip":"<ADDR>",.*"status":40[13],"jellyfin_login":"1"}'';
        settings = {
          backend = "auto";
          logpath = accessLog;
          port = "https";
          maxretry = 5;
          findtime = "10m";
        };
      };
    };

    # Keeps the record pointed at the home address. DNS only: Cloudflare's
    # terms forbid proxying video on its free plan.
    services.cloudflare-dyndns = {
      enable = true;
      apiTokenFile = config.dotfiles.fnox.secrets.CLOUDFLARE_DNS_API_TOKEN.path;
      domains = [ domain ];
      proxied = false;
    };
    dotfiles.fnox.secrets.CLOUDFLARE_DNS_API_TOKEN = {
      path = "/run/secrets/cloudflare-dyndns/api_token";
      requiredBy = [ "cloudflare-dyndns.service" ];
    };
  };
}

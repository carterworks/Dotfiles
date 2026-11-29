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
  # A wildcard, so that Certificate Transparency logs, which scanners watch for
  # new names, show only the zone and not Jellyfin's name.
  certName = "cartermcbri.de";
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

  lanSubnet = "192.168.4.0/22";

  # Clients Jellyfin treats as at home: the LAN and the tailnet. Admins are
  # allowed in from these only, so they must never include an address the
  # internet can arrive from.
  localSubnets = [
    lanSubnet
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

    # Audio preferences exist only per user, and by default Jellyfin plays the
    # track a file flags as default whatever its language, which in much of
    # the library is Russian. This runs before Jellyfin migrates its schema,
    # so a release that moves these columns must not keep Jellyfin down.
    db=${jellyfin.dataDir}/data/jellyfin.db
    if [[ -e $db ]]; then
      ${lib.getExe pkgs.sqlite} -cmd '.timeout 5000' "$db" \
        "UPDATE Users SET AudioLanguagePreference = 'eng', PlayDefaultAudioTrack = 0;" ||
        echo "jellyfin: could not set the users' audio preferences" >&2
    fi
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

  # The router forwards 443 from US addresses only, as DB-IP's free country
  # list places them (CC BY 4.0, https://db-ip.com). Servers rented in US data
  # centres still get through, and family abroad do not. The set's type is
  # fixed once it exists, so a change to it needs a new set name as well.
  countrySet = "jellyfin-countries";
  countrySetType = "hash:net family inet maxelem 1048576";
  ipset = lib.getExe pkgs.ipset;
  updateCountries = pkgs.writeShellScript "jellyfin-countries" ''
    set -euo pipefail
    list=$STATE_DIRECTORY/us.list
    download=$(mktemp)
    trap 'rm -f "$download" "$download.list"' EXIT

    load() {
      {
        echo "create ${countrySet} ${countrySetType}"
        echo "create ${countrySet}-new ${countrySetType}"
        echo "flush ${countrySet}-new"
        sed 's/^/add ${countrySet}-new /' "$list"
        echo "swap ${countrySet}-new ${countrySet}"
        echo "destroy ${countrySet}-new"
      } | ${ipset} restore -exist
      echo "Loaded $(wc -l < "$list") US ranges."
    }

    # At boot the set is empty, so the copy on disk goes in before the
    # download, which can take minutes.
    if [[ -s $list ]]; then
      load
    fi

    # A month's list appears on the first, so last month's stands in until then.
    fetched=0
    for month in "$(date -u +%Y-%m)" "$(date -u -d "$(date -u +%Y-%m-01) -1 month" +%Y-%m)"; do
      url=$(printf ${lib.escapeShellArg cfg.countryList.url} "$month")
      if ${lib.getExe pkgs.curl} -fsS --connect-timeout 15 --retry 3 -m 300 -o "$download" "$url"; then
        fetched=1
        break
      fi
    done

    # A truncated or broken list would shut everyone out, so one with fewer
    # addresses than the US has is refused and the last good one kept.
    if (( fetched )) && ${pkgs.gzip}/bin/gzip -dc "$download" |
      ${lib.getExe pkgs.gawk} -F, '$3 == "US" && $1 !~ /:/ { print $1 "-" $2 }' > "$download.list"; then
      addresses=$(${lib.getExe pkgs.gawk} -F '[-.]' \
        '{ n += ($5 - $1) * 16777216 + ($6 - $2) * 65536 + ($7 - $3) * 256 + ($8 - $4) + 1 } END { printf "%.0f", n }' \
        "$download.list")
      if (( addresses >= ${toString cfg.countryList.minAddresses} )); then
        mv "$download.list" "$list"
        load
      else
        echo "The list has only $addresses US addresses; keeping the previous one." >&2
      fi
    else
      echo "Could not fetch the country list; keeping the previous one." >&2
    fi

    # A refresh that fails now and then is harmless; the unit fails only when
    # nothing is loaded or the list has gone two months without one.
    if [[ ! -s $list ]]; then
      echo "No country list, so only the LAN reaches Jellyfin." >&2
      exit 1
    fi
    if [[ -n $(find "$list" -mtime +60) ]]; then
      echo "The country list is over 60 days old." >&2
      exit 1
    fi
  '';
in
{
  imports = [ ./caddy-logs.nix ];

  options.dotfiles.jellyfin = {
    lanInterface = lib.mkOption {
      type = lib.types.str;
      default = "eth0";
      description = "Interface with the LAN address, where the router's forward of 443 arrives.";
    };
    countryList = {
      url = lib.mkOption {
        type = lib.types.str;
        default = "https://download.db-ip.com/free/dbip-country-lite-%s.csv.gz";
        description = "Gzipped country list in DB-IP's CSV format; `%s` becomes the year and month.";
      };
      minAddresses = lib.mkOption {
        type = lib.types.ints.positive;
        # The US has about 1.46 billion.
        default = 1000000000;
        description = "Fewest US IPv4 addresses a list may have before it is refused.";
      };
    };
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

    # Let's Encrypt checks from several continents, which the US-only firewall
    # would refuse, so the certificate comes through a DNS record instead.
    security.acme = {
      acceptTerms = true;
      certs.${certName} = {
        domain = "*.${certName}";
        dnsProvider = "cloudflare";
        credentialFiles.CLOUDFLARE_DNS_API_TOKEN_FILE =
          config.dotfiles.fnox.secrets.CLOUDFLARE_DNS_API_TOKEN.path;
      };
    };

    services.caddy.enable = true;
    # The LAN address comes from DHCP, and Caddy exits for good, every site
    # with it, if it starts before the address is there.
    boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;
    # Nothing listens for plain HTTP.
    services.caddy.globalConfig = ''
      auto_https disable_redirects
    '';
    services.caddy.virtualHosts.${domain} = {
      useACMEHost = certName;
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
    # The set starts empty at boot, so the site is closed to the internet until
    # jellyfin-countries fills it, from the copy on disk if the download fails.
    # A failed command here would leave the whole firewall off, so a set that
    # cannot be made leaves 443 to the LAN alone instead.
    networking.firewall.extraPackages = [ pkgs.ipset ];
    networking.firewall.extraCommands = ''
      iptables -A nixos-fw -i ${cfg.lanInterface} -p tcp --dport 443 -s ${lanSubnet} -j nixos-fw-accept
      if ipset create -exist ${countrySet} ${countrySetType}; then
        iptables -A nixos-fw -i ${cfg.lanInterface} -p tcp --dport 443 -m set --match-set ${countrySet} src -j nixos-fw-accept ||
          echo "jellyfin: cannot match ${countrySet}; 443 is open to the LAN only" >&2
      else
        echo "jellyfin: cannot create ${countrySet}; 443 is open to the LAN only" >&2
      fi
    '';
    systemd.services.jellyfin-countries = {
      description = "Load the US address ranges allowed to reach Jellyfin";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "firewall.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = updateCountries;
        StateDirectory = "jellyfin-countries";
      };
    };
    systemd.timers.jellyfin-countries = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "daily";
        RandomizedDelaySec = "1h";
        Persistent = true;
      };
    };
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
      requiredBy = [
        "cloudflare-dyndns.service"
        "acme-order-renew-${certName}.service"
      ];
    };
  };
}

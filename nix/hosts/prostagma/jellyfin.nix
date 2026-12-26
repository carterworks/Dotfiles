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
  certName = "cartermcbri.de";
  port = 8096;
  dataDir = "/mnt/truenas/vm-data/jellyfin";
  accessLog = "${config.services.caddy.logDir}/access-jellyfin.log";

  libraryDirs = map (name: "/mnt/truenas/media/${name}") [
    "audiobooks"
    "comics"
    "ebooks"
    "movies"
    "music"
    "tvshows"
  ];

  lanSubnet = "192.168.4.0/22";

  # Admins may log in from these, so never include an address the internet can arrive from.
  localSubnets = [
    lanSubnet
    "100.64.0.0/10"
    "fd7a:115c:a1e0::/48"
  ];

  enforceSettings = pkgs.writeShellScript "jellyfin-enforce-settings" ''
    set -euo pipefail
    xml=${lib.getExe pkgs.xmlstarlet}

    network=${jellyfin.configDir}/network.xml
    if [[ ! -e $network ]]; then
      printf '%s\n' '<?xml version="1.0" encoding="utf-8"?>' \
        '<NetworkConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" />' \
        > "$network"
    fi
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

    system=${jellyfin.configDir}/system.xml
    [[ ! -e $system ]] || "$xml" ed -L -u /ServerConfiguration/TrickplayOptions/EnableHwAcceleration -v true "$system"

    for options in ${dataDir}/root/default/*/options.xml; do
      [[ -e $options ]] || continue
      args=(-d /LibraryOptions/MetadataSavers -s /LibraryOptions -t elem -n MetadataSavers)
      for name in SaveLocalMetadata SaveSubtitlesWithMedia SaveLyricsWithMedia SaveTrickplayWithMedia; do
        args+=(-d "/LibraryOptions/$name" -s /LibraryOptions -t elem -n "$name" -v false)
      done
      "$xml" ed -L "''${args[@]}" "$options"
    done

    db=${jellyfin.dataDir}/data/jellyfin.db
    if [[ -e $db ]]; then
      ${lib.getExe pkgs.sqlite} -cmd '.timeout 5000' "$db" \
        "UPDATE Users SET AudioLanguagePreference = 'eng', PlayDefaultAudioTrack = 0;" ||
        echo "jellyfin: could not set the users' audio preferences" >&2
    fi
  '';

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
    "$ip6tables" -A jellyfin-egress "''${match[@]}" -j REJECT
  '';

  # US addresses only. Changing the type needs a new set name. IP data by DB-IP, CC BY 4.0: https://db-ip.com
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

    if [[ -s $list ]]; then
      load
    fi

    fetched=0
    for month in "$(date -u +%Y-%m)" "$(date -u -d "$(date -u +%Y-%m-01) -1 month" +%Y-%m)"; do
      url=$(printf ${lib.escapeShellArg cfg.countryList.url} "$month")
      if ${lib.getExe pkgs.curl} -fsS --connect-timeout 15 --retry 3 -m 300 -o "$download" "$url"; then
        fetched=1
        break
      fi
    done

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
        default = 1000000000;
        description = "Fewest US IPv4 addresses a list may have before it is refused.";
      };
    };
  };

  config = {
    services.jellyfin = {
      enable = true;
      user = "apps";
      group = "apps";
      inherit dataDir;
      cacheDir = "${dataDir}/cache";
      hardwareAcceleration = {
        enable = true;
        type = "qsv";
        device = "/dev/dri/renderD128";
      };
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
      serviceConfig = {
        ProtectSystem = lib.mkForce "strict";
        ProtectHome = true;
        PrivateTmp = lib.mkForce true;
        # Jellyfin faces the internet but runs as apps, which can write every media share.
        TemporaryFileSystem = [
          "/mnt/truenas:ro"
          "/srv:ro"
          "/var/lib:ro"
          "/var/cache:ro"
        ];
        InaccessiblePaths = map (path: "-${path}") [
          "/run/beszel-hub"
          "/run/copyparty"
          "/run/immich"
          "/run/postgresql"
          "/run/rpcbind.sock"
          "/run/ssh-unix-local"
          "/run/tailscale"
        ];
        PrivatePIDs = true;
        BindPaths = [ dataDir ];
        BindReadOnlyPaths = libraryDirs;
        ExecStartPre = [
          "+${egressRules}"
          "${enforceSettings}"
        ];
      };
    };
    systemd.services.jellyfin-dirs = {
      description = "Create Jellyfin data directories on NFS storage";
      unitConfig.RequiresMountsFor = [ "/mnt/truenas/vm-data" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "apps";
        Group = "apps";
      };
      script = "install -d -m 0700 ${dataDir}/{config,log,cache}";
    };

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
    boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;
    services.caddy.globalConfig = "auto_https disable_redirects";
    services.caddy.virtualHosts.${domain} = {
      useACMEHost = certName;
      extraConfig = ''
        bind ${fleet.lan.prostagma}

        header {
          Strict-Transport-Security "max-age=31536000"
          X-Content-Type-Options nosniff
          Referrer-Policy same-origin
        }

        @metrics path_regexp (?i)^/metrics
        respond @metrics 404

        @login {
          method POST
          path_regexp (?i)^/users/(authenticatebyname|[^/]+/authenticate)/?$
        }
        log_append @login jellyfin_login 1

        reverse_proxy 127.0.0.1:${toString port}
      '';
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
    systemd.tmpfiles.rules = [ "f ${accessLog} 0640 caddy caddy -" ];

    services.fail2ban = {
      enable = true;
      ignoreIP = localSubnets;
      bantime = "1h";
      bantime-increment.enable = true;
      jails.jellyfin = {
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

    services.cloudflare-dyndns = {
      enable = true;
      apiTokenFile = config.dotfiles.fnox.secrets.CLOUDFLARE_DNS_API_TOKEN.path;
      domains = [ domain ];
      # Cloudflare's free plan forbids proxying video.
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

{ pkgs, ... }:

let
  inherit (import ../../lib/fleet.nix) tailnetDomain;
  port = 8199;
  host = "prostagma.${tailnetDomain}:${toString port}";
  storage = "/srv/apps/attic";
  sizeCapGiB = 30;
  secretFile = "/var/lib/secrets/attic/environment";
in
{
  services.postgresql = {
    enable = true;
    ensureDatabases = [ "atticd" ];
    ensureUsers = [
      {
        name = "atticd";
        ensureDBOwnership = true;
      }
    ];
  };

  services.atticd = {
    enable = true;
    environmentFile = secretFile;
    settings = {
      listen = "[::]:${toString port}";
      allowed-hosts = [ host ];
      api-endpoint = "http://${host}/";
      database.url = "postgresql:///atticd?host=/run/postgresql&user=atticd";
      storage = {
        type = "local";
        path = storage;
      };
      compression = {
        type = "zstd";
        level = 3;
      };
      garbage-collection.default-retention-period = "14 days";
    };
  };

  # A fixed user: a reassigned DynamicUser uid could not write the storage.
  users.users.atticd = {
    isSystemUser = true;
    group = "atticd";
  };
  users.groups.atticd = { };

  systemd.tmpfiles.rules = [ "d ${storage} 0750 atticd atticd -" ];

  systemd.services.atticd-secret = {
    description = "Generate the Attic token signing secret";
    unitConfig.ConditionPathExists = "!${secretFile}";
    path = [ pkgs.openssl ];
    serviceConfig.Type = "oneshot";
    script = ''
      set -o pipefail
      umask 077
      install -d -m 0700 "$(dirname ${secretFile})"
      secret="$(openssl genrsa -traditional 4096 | base64 -w0)"
      printf 'ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64=%s\n' "$secret" > ${secretFile}.tmp
      mv ${secretFile}.tmp ${secretFile}
    '';
  };

  systemd.services.atticd = {
    after = [
      "atticd-secret.service"
      "prostagma-app-storage.service"
    ];
    requires = [
      "atticd-secret.service"
      "prostagma-app-storage.service"
    ];
    unitConfig.RequiresMountsFor = [ storage ];
  };

  systemd.services.atticd-size-guard = {
    description = "Stop Attic before ${storage} passes ${toString sizeCapGiB} GiB";
    environment.CAP_BYTES = toString (sizeCapGiB * 1024 * 1024 * 1024);
    serviceConfig.Type = "oneshot";
    script = ''
      set -o pipefail
      used="$(du -sB1 ${storage} | cut -f1)"
      if [ "$used" -gt "$CAP_BYTES" ]; then
        systemctl stop atticd.service
        echo "Stopped atticd: ${storage} uses $((used >> 30)) GiB, over the $((CAP_BYTES >> 30)) GiB cap. Raise sizeCapGiB or shorten the retention, deploy, then start atticd." >&2
        exit 1
      fi
    '';
  };
  systemd.timers.atticd-size-guard = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "5min";
    };
  };

  # atticd cannot bind to the tailnet address, so this rule alone keeps the port off the LAN.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];
}

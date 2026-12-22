{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (import ../../lib/fleet.nix) tailnetDomain;
  hub = config.services.beszel.hub;
  dataDir = "/srv/apps/beszel-hub";
  # The hub deletes every system not listed here.
  agents = [
    "prostagma"
    "scylla"
    "eltoro"
    "raspberrypi"
  ];
  systemsEnabled = config.dotfiles.beszel.hubKey != null;

  withoutToken = ''
    format filter {
      wrap json
      request>headers>X-Token delete
    }
  '';

  prepare = pkgs.writeShellScript "beszel-hub-prepare" ''
    set -euo pipefail
    USER_EMAIL=carter@carter.works USER_PASSWORD="$(${lib.getExe pkgs.openssl} rand -base64 32)" \
      ${hub.package}/bin/beszel-hub migrate up
    ${lib.getExe pkgs.sqlite} beszel_data/data.db "UPDATE users SET role = 'readonly'"
    ${lib.optionalString systemsEnabled ''
      {
        echo "systems:"
        for host in ${lib.escapeShellArgs agents}; do
          printf '  - name: %s\n    host: %s.${tailnetDomain}\n    token: %s\n' \
            "$host" "$host" "$(cat "$CREDENTIALS_DIRECTORY/$host")"
        done
      } > beszel_data/config.yml.tmp
      mv beszel_data/config.yml.tmp beszel_data/config.yml
    ''}
  '';
in
{
  imports = [ ./caddy-logs.nix ];

  services.beszel.hub = {
    enable = true;
    port = 8091;
    inherit dataDir;
    environment = {
      APP_URL = "https://beszel.${tailnetDomain}";
      # Logs in whoever this header names, so the hub must stay on loopback behind Caddy.
      TRUSTED_AUTH_HEADER = "Remote-Email";
      DISABLE_PASSWORD_AUTH = "true";
      CONTAINER_DETAILS = "false";
    };
  };

  users.users.beszel-hub = {
    isSystemUser = true;
    group = "beszel-hub";
  };
  users.groups.beszel-hub = { };

  systemd.tmpfiles.rules = [ "d ${dataDir} 0750 beszel-hub beszel-hub -" ];

  services.caddy = {
    virtualHosts."http://beszel.${tailnetDomain}".logFormat = ''
      output file ${config.services.caddy.logDir}/access-http:__beszel.${tailnetDomain}.log
      ${withoutToken}
    '';
  };

  systemd.services.beszel-hub = {
    after = [ "prostagma-app-storage.service" ];
    requires = [ "prostagma-app-storage.service" ];
    unitConfig.RequiresMountsFor = [ dataDir ];
    serviceConfig = {
      ExecStartPre = lib.mkBefore [ prepare ];
      LoadCredential = lib.mkIf systemsEnabled (
        map (host: "${host}:${config.dotfiles.fnox.secrets."BESZEL_TOKEN_${lib.toUpper host}".path}") agents
      );
    };
  };

  dotfiles.fnox.secrets = lib.mkIf systemsEnabled (
    lib.listToAttrs (
      map (host: {
        name = "BESZEL_TOKEN_${lib.toUpper host}";
        value = {
          path = "/run/secrets/beszel/${host}-token";
          requiredBy = [ "beszel-hub.service" ];
        };
      }) agents
    )
  );

  services.beszel.agent.environment = {
    SKIP_SYSTEMD = false;
    SKIP_SYSTEMD_LOGS = true;
    # No NFS mounts: a TrueNAS outage would hang the agent.
    EXTRA_FILESYSTEMS = "/srv/apps";
    GPU_COLLECTOR = [ "intel_sysfs" ];
  };
}

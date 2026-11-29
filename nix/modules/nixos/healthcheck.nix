# Pings this host's healthchecks.io check every 5 minutes: a success while no
# unit has failed or keeps restarting, a failure listing those units otherwise. The check
# alerts on a failure ping, and on pings stopping, so it also catches a host
# that is down or a timer that no longer runs (docs/monitoring.md).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dotfiles.healthcheck;
  host = config.networking.hostName;
  secret = "HEALTHCHECK_URL_${lib.toUpper host}";

  ping = pkgs.writeShellScript "healthcheck" ''
    set -euo pipefail
    export LC_ALL=C
    awk=${lib.getExe pkgs.gawk}
    url=$(< "$CREDENTIALS_DIRECTORY/url")
    curl=(${lib.getExe pkgs.curl} -fsS -m 30 --retry 5 -o /dev/null)

    failed=$(systemctl list-units --state=failed --no-legend --plain | "$awk" '{ print $1 }')

    # A service that restarts forever never reaches failed, so restarts are
    # counted between runs instead: three in one interval count as a loop.
    counts=$STATE_DIRECTORY/restarts
    current=$(systemctl show '*.service' -p Id -p NRestarts |
      "$awk" -v RS= '{
        for (i = 1; i <= NF; i++) {
          if ($i ~ /^Id=/) id = substr($i, 4)
          if ($i ~ /^NRestarts=/) n = substr($i, 11)
        }
        print id, n
      }' | sort)
    looping=""
    if [[ -f $counts ]]; then
      looping=$(join "$counts" <(printf '%s\n' "$current") | "$awk" '$3 - $2 >= 3 { print $1 }')
    fi
    printf '%s\n' "$current" > "$counts"

    if [[ -z $failed && -z $looping ]]; then
      "''${curl[@]}" "$url"
    else
      {
        [[ -z $failed ]] || printf 'Failed units on %s:\n%s\n' ${lib.escapeShellArg host} "$failed"
        [[ -z $looping ]] || printf 'Restarting over and over on %s:\n%s\n' ${lib.escapeShellArg host} "$looping"
      } | "''${curl[@]}" --data-binary @- "$url/fail"
    fi
  '';
in
{
  imports = [ ./secrets.nix ];

  options.dotfiles.healthcheck = {
    enable = lib.mkEnableOption "the healthchecks.io ping for this host";
    urlFile = lib.mkOption {
      type = lib.types.path;
      default = config.dotfiles.fnox.secrets.${secret}.path;
      defaultText = lib.literalExpression ''config.dotfiles.fnox.secrets."HEALTHCHECK_URL_<HOST>".path'';
      description = "File holding the check's ping URL.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.healthcheck = {
      description = "Report failed units to healthchecks.io";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = ping;
        LoadCredential = "url:${cfg.urlFile}";
        DynamicUser = true;
        StateDirectory = "healthcheck";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
      };
    };
    systemd.timers.healthcheck = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "5min";
      };
    };

    dotfiles.fnox.secrets.${secret} = {
      path = "/run/secrets/healthcheck/url";
      requiredBy = [ "healthcheck.service" ];
    };
  };
}

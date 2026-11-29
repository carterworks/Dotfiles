# Starts the "Jellyfin from outside" workflow (.github/workflows/jellyfin-outside.yml)
# at 7 and 37 past each hour. GitHub runs this repository's scheduled
# workflows 7 to 12 hours late, but a dispatched one within seconds. If this
# stops, the check alerts on missing pings, and a failed run shows in the
# host's own check (docs/monitoring.md).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dotfiles.jellyfinOutside;

  dispatch = pkgs.writeShellScript "jellyfin-outside" ''
    set -uo pipefail
    # Through curl's config on stdin, so the token stays off the command line.
    code=$(printf 'header = "Authorization: Bearer %s"\n' "$(< "$CREDENTIALS_DIRECTORY/token")" |
      ${lib.getExe pkgs.curl} -K - -sS -m 30 --retry 5 -o /dev/null -w '%{http_code}' \
        -H 'Accept: application/vnd.github+json' \
        --data '{"ref":"main"}' \
        ${lib.escapeShellArg "${cfg.apiUrl}/repos/carterworks/Dotfiles/actions/workflows/jellyfin-outside.yml/dispatches"})
    # Only a refused token or a wrong workflow fails the unit, which the
    # host's check reports at once. An outage at GitHub or at home leaves the
    # outside check without a ping, and it alerts after its grace.
    case $code in
      2??) ;;
      401 | 403 | 404 | 422)
        echo "GitHub refused the dispatch: HTTP $code" >&2
        exit 1
        ;;
      *) echo "No dispatch this time: HTTP $code" >&2 ;;
    esac
  '';
in
{
  imports = [ ./secrets.nix ];

  options.dotfiles.jellyfinOutside = {
    enable = lib.mkEnableOption "starting the Jellyfin outside check on a timer";
    tokenFile = lib.mkOption {
      # A string, not a path, so a local file is never copied into the store.
      type = lib.types.str;
      default = config.dotfiles.fnox.secrets.GITHUB_DISPATCH_TOKEN.path;
      defaultText = lib.literalExpression "config.dotfiles.fnox.secrets.GITHUB_DISPATCH_TOKEN.path";
      description = "File holding a GitHub token that may start this repository's workflows.";
    };
    apiUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://api.github.com";
      description = "GitHub's API; the test points it at a stand-in.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.jellyfin-outside = {
      description = "Start the Jellyfin from outside workflow";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = dispatch;
        LoadCredential = "token:${cfg.tokenFile}";
        DynamicUser = true;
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
    systemd.timers.jellyfin-outside = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "*:07,37";
    };

    dotfiles.fnox.secrets.GITHUB_DISPATCH_TOKEN = {
      path = "/run/secrets/jellyfin-outside/token";
      requiredBy = [ "jellyfin-outside.service" ];
    };
  };
}

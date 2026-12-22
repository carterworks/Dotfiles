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
    code=$(printf 'header = "Authorization: Bearer %s"\n' "$(< "$CREDENTIALS_DIRECTORY/token")" |
      ${lib.getExe pkgs.curl} -K - -sS -m 30 --retry 5 -o /dev/null -w '%{http_code}' \
        -H 'Accept: application/vnd.github+json' \
        --data '{"ref":"main"}' \
        ${lib.escapeShellArg "${cfg.apiUrl}/repos/carterworks/Dotfiles/actions/workflows/jellyfin-outside.yml/dispatches"})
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

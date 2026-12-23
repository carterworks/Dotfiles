{
  config,
  lib,
  pkgs,
  ...
}:

let
  dumps = "/run/backup-apps";
  skipped = map (dir: "/srv/apps/${dir}") (
    lib.splitString " " "attic backrest/cache backrest/tmp docker immich-cache postgresql"
  );
  exclude = pkgs.writeText "backup-apps-exclude" ''
    ${lib.concatStringsSep "\n" skipped}
    /srv/apps/**/*.db
    /srv/apps/**/*.db-*
    /srv/apps/**/*.sqlite
    /srv/apps/**/*.sqlite-*
  '';

  jobs = {
    backup-apps = {
      at = "01:00";
      check = "HEALTHCHECK_URL_APPS_BACKUP";
      script = ''
        runuser -u postgres -- pg_dumpall --exclude-database=immich > ${dumps}/postgresql.sql
        find /srv/apps \( -path ${lib.concatStringsSep " -o -path " skipped} \) -prune -o -type f -size +0 \
          \( -name '*.db' -o -name '*.sqlite' \) -print0 |
          while IFS= read -rd "" database; do
            mkdir -p "${dumps}$(dirname "$database")"
            sqlite3 -cmd '.timeout 60000' "file:$database?mode=rw" ".backup '${dumps}$database'"
            [[ $(sqlite3 "${dumps}$database" 'PRAGMA quick_check') == ok ]]
          done
        restic backup --retry-lock 3h --tag apps --exclude-file ${exclude} /srv/apps /var/lib/secrets ${dumps}
        restic forget --retry-lock 3h --tag apps --group-by tags --keep-daily 30 --keep-weekly 8 --keep-monthly 12
      '';
    };
    backup-home-assistant-check = {
      at = "07:00";
      check = "HEALTHCHECK_URL_HOME_ASSISTANT_BACKUP";
      script = ''
        newest=$(find /mnt/truenas/private/users/homeassistant -iname 'automatic_backup_*.tar' -mmin -720 -print -quit)
        tar -tf "$newest"
      '';
    };
  };
in
{
  systemd.services = lib.mapAttrs (name: job: {
    path = [
      config.services.postgresql.package
      pkgs.curl
      pkgs.gnutar
      pkgs.restic
      pkgs.sqlite
      pkgs.util-linux
    ];
    startAt = job.at;
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RuntimeDirectory = name;
      RuntimeDirectoryMode = "0700";
      CacheDirectory = name;
      Environment = "RESTIC_CACHE_DIR=%C/${name}";
      LoadCredential = "url:${config.dotfiles.fnox.secrets.${job.check}.path}";
      EnvironmentFile = lib.mkIf (
        name == "backup-apps"
      ) config.dotfiles.fnox.secrets.BACKUP_APPS_ENV.path;
    };
    script = ''
      set -o pipefail
      ${job.script}
      curl -fsS -m 30 --retry 5 -o /dev/null "$(< "$CREDENTIALS_DIRECTORY/url")"
    '';
  }) jobs;

  dotfiles.fnox.secrets = {
    BACKUP_APPS_ENV = {
      path = "/run/secrets/backups/apps.env";
      requiredBy = [ "backup-apps.service" ];
    };
  }
  // lib.mapAttrs' (name: job: {
    name = job.check;
    value = {
      path = "/run/secrets/backups/${name}-url";
      requiredBy = [ "${name}.service" ];
    };
  }) jobs;
}

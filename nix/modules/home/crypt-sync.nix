{ config, pkgs, ... }:

let
  profile = "${config.xdg.dataHome}/ly.anoma.inbox/profile";
in
{
  systemd.user.services.crypt-sync = {
    Unit = {
      Description = "Sync Crypt mail while the app is closed";
      ConditionPathExists = "${profile}/mail.sqlite3";
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.crypt}/bin/inboxctl --profile ${profile} sync --all";
      SuccessExitStatus = [ 75 ];
    };
  };

  systemd.user.timers.crypt-sync = {
    Unit = {
      Description = "Sync Crypt mail every five minutes";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Timer = {
      OnActiveSec = "1min";
      OnUnitActiveSec = "5min";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}

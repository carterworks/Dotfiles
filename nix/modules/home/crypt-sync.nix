{ config, pkgs, ... }:

let
  profile = "${config.xdg.dataHome}/ly.anoma.inbox/profile";
in
{
  # Crypt syncs only while its window is open. `inbox --serve` would sync on
  # its own, but it reads saved logins from the keyring once at start and never
  # again: started before KWallet unlocks, it runs with no accounts and never
  # syncs. It also holds the profile lock, so a plain `inbox` launch refuses to
  # open. A one-shot `inboxctl sync --all` reads the keyring on every run and
  # holds the lock for about a second. Background sync fetches INBOX only;
  # other folders still come down when opened in the app.
  #
  # Not yet on the Mac. There it would be a launchd.agents entry in the "gui"
  # domain (so the login Keychain is unlocked) with StartInterval = 300,
  # running ${pkgs.crypt}/bin/inboxctl --profile "$HOME/Library/Application
  # Support/ly.anoma.inbox/profile" sync --all. That wrapper sets argv[0] to
  # inboxctl, which the multicall binary dispatches on. launchd has no
  # SuccessExitStatus, so exit 75 would only show in the agent's log.
  systemd.user.services.crypt-sync = {
    Unit = {
      Description = "Sync Crypt mail while the app is closed";
      ConditionPathExists = "${profile}/mail.sqlite3";
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${pkgs.crypt}/bin/inboxctl --profile ${profile} sync --all";
      # 75: the app or its service has the profile open and is syncing itself.
      SuccessExitStatus = [ 75 ];
    };
  };

  # Bound to the graphical session so it runs only once KWallet can be
  # unlocked; with linger, a timer on timers.target would fail every run
  # between boot and login.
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

{
  config,
  fleet,
  lib,
  ...
}:

{
  services.ntfy-sh = {
    enable = true;
    settings = {
      base-url = "https://ntfy.${fleet.tailnetDomain}";
      listen-http = "127.0.0.1:2586";
      behind-proxy = true;
      upstream-base-url = "https://ntfy.sh";
      auth-default-access = "write-only";
      auth-users = [ "carter:$2b$10$7V73NEB4TwIw00C5LixY8.ChSz7xbOVAQodVNdIA0Liuu89rpGydC:admin" ];
      enable-login = true;
    };
  };

  systemd.services.tailscale-services.script = lib.mkAfter ''
    "$tailscale" serve --service=svc:ntfy --https=443 http://${config.services.ntfy-sh.settings.listen-http}
  '';
}

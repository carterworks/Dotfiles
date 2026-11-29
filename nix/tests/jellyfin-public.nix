# prostagma's Jellyfin as the internet sees it: through the router's forward
# to Caddy on the LAN address. `client` stands in for the internet and for a
# server Jellyfin fetches metadata from.
let
  fleet = import ../lib/fleet.nix;
  lan = fleet.lan.prostagma;
  domain = "jellyfin.cartermcbri.de";
  certName = "cartermcbri.de";
  clientAddress = "198.51.100.10";
  adminPassword = "admin-test-password";
  familyPassword = "family-test-password";
  libraries = [
    "audiobooks"
    "comics"
    "ebooks"
    "movies"
    "music"
    "tvshows"
  ];
in
{
  name = "jellyfin-public";

  nodes = {
    prostagma =
      {
        lib,
        pkgs,
        ...
      }:
      {
        imports = [
          ../modules/nixos/secrets.nix
          ../hosts/prostagma/jellyfin.nix
        ];
        _module.args.fleet = fleet;
        virtualisation = {
          vlans = [ 1 ];
          # Jellyfin refuses to start with less than 2 GiB free.
          diskSize = 4096;
          memorySize = 2048;
        };
        networking.interfaces.eth1.ipv4 = {
          addresses = lib.mkForce [
            {
              address = lan;
              prefixLength = 22;
            }
          ];
          routes = [
            {
              address = "198.51.100.0";
              prefixLength = 24;
            }
          ];
        };
        dotfiles.jellyfin = {
          lanInterface = "eth1";
          countryList = {
            url = "http://${clientAddress}:8080/countries.csv.gz";
            minAddresses = 256;
          };
        };

        # No ACME CA and no Cloudflare here: Caddy serves the module's
        # self-signed stand-in certificate.
        systemd.services."acme-order-renew-${certName}".enable = lib.mkForce false;
        systemd.timers."acme-renew-${certName}".enable = lib.mkForce false;
        security.acme.certs.${certName}.credentialFiles = lib.mkForce { };
        services.cloudflare-dyndns.enable = lib.mkForce false;
        dotfiles.fnox.secrets = lib.mkForce { };

        users.users.apps = {
          isSystemUser = true;
          group = "apps";
        };
        users.groups.apps = { };
        # Plain directories in place of the NFS shares, with something apps
        # can read that Jellyfin must not see.
        systemd.tmpfiles.rules = [
          "d /mnt/truenas/vm-data 0775 root apps -"
          "d /mnt/truenas/vm-data/plex 0700 apps apps -"
          "f /mnt/truenas/vm-data/plex/secret 0600 apps apps - plex"
          "d /mnt/truenas/immich 0700 apps apps -"
          "d /srv/apps 0755 apps apps -"
          "f /srv/apps/secret 0644 apps apps - indexer"
          "d /var/lib/copyparty 0755 apps apps -"
          "f /var/lib/copyparty/secret 0644 apps apps - sessions"
          "d /run/copyparty 0755 apps apps -"
          "f /run/copyparty/copyparty.conf 0644 apps apps - passwords"
          "d /run/tailscale 0755 root root -"
          "f /run/tailscale/tailscaled.sock 0666 root root -"
        ]
        ++ map (name: "d /mnt/truenas/media/${name} 0775 apps apps -") libraries;

        # Stands in for Plex and copyparty, which also run as apps.
        systemd.services.apps-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            User = "apps";
            ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
          };
        };

        # Stands in for the loopback services that leave login to Caddy.
        systemd.services.loopback-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server --bind 127.0.0.1 9999 --directory /var/empty";
        };

        environment.systemPackages = [
          pkgs.curl
          pkgs.fail2ban
        ];
      };

    client =
      { lib, pkgs, ... }:
      {
        virtualisation.vlans = [ 1 ];
        networking.interfaces.eth1.ipv4 = {
          addresses = lib.mkForce [
            {
              address = clientAddress;
              prefixLength = 24;
            }
          ];
          routes = [
            {
              address = "192.168.4.0";
              prefixLength = 22;
            }
          ];
        };
        networking.firewall.allowedTCPPorts = [ 8080 ];
        # Also serves the country list, in DB-IP's format.
        systemd.tmpfiles.rules = [ "d /var/www 0755 root root -" ];
        systemd.services.internet-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server --bind 0.0.0.0 8080 --directory /var/www";
        };
        environment.systemPackages = [ pkgs.curl ];
      };
  };

  testScript = ''
    import base64
    import json

    lan = "${lan}"
    domain = "${domain}"
    client_address = "${clientAddress}"
    local_subnets = ["192.168.4.0/22", "100.64.0.0/10", "fd7a:115c:a1e0::/48"]
    auth = 'MediaBrowser Client="test", Device="vm", DeviceId="test", Version="1"'
    public = f"https://{domain}"
    through_caddy = f"--resolve {domain}:443:{lan} --cacert /tmp/root.crt"
    access_log = "/var/log/caddy/access-jellyfin.log"


    def api(machine, method, path, body=None, token=None, base="http://127.0.0.1:8096", args=""):
        """Status and decoded body of a Jellyfin API call."""
        header = auth + (f', Token="{token}"' if token else "")
        cmd = f"curl -sS -o /tmp/body -w '%{{http_code}}' -X {method} {args} -H 'Authorization: {header}'"
        if body is not None:
            encoded = base64.b64encode(json.dumps(body).encode()).decode()
            machine.succeed(f"echo {encoded} | base64 -d > /tmp/request")
            cmd += " -H 'Content-Type: application/json' --data @/tmp/request"
        status = int(machine.succeed(f"{cmd} '{base}{path}'"))
        text = machine.succeed("cat /tmp/body")
        return status, json.loads(text) if text.startswith(("{", "[")) else text


    def login(machine, user, password, **kwargs):
        return api(machine, "POST", "/Users/AuthenticateByName", {"Username": user, "Pw": password}, **kwargs)


    def from_internet(method, path, body=None, args=""):
        return api(client, method, path, body, base=public, args=f"{through_caddy} {args}")


    def wait_for_jellyfin():
        prostagma.wait_for_unit("jellyfin.service")
        prostagma.wait_until_succeeds("curl -sf http://127.0.0.1:8096/health | grep -q Healthy", timeout=300)


    def publish_countries(*rows):
        """Serve a country list with these (first, last, country) rows."""
        csv = "".join(f"{first},{last},{country}\n" for first, last, country in rows)
        encoded = base64.b64encode(csv.encode()).decode()
        client.succeed(f"echo {encoded} | base64 -d | gzip > /var/www/countries.csv.gz")


    def update_countries():
        return prostagma.execute("systemctl start jellyfin-countries.service")[0] == 0


    start_all()
    wait_for_jellyfin()
    prostagma.wait_for_unit("caddy.service")
    prostagma.wait_for_unit("fail2ban.service")
    client.wait_for_unit("internet-stand-in.service")

    # The internet stand-in is a US address, and the list also carries ranges
    # that must be left out: another country's and IPv6.
    us_list = [
        ("198.51.100.0", "198.51.100.255", "US"),
        ("203.0.113.0", "203.0.113.255", "DE"),
        ("2001:db8::", "2001:db8::ffff", "US"),
    ]
    publish_countries(*us_list)
    assert update_countries()

    with subtest("first-run setup"):
        prostagma.wait_until_succeeds(f"curl -sf -H 'Authorization: {auth}' http://127.0.0.1:8096/Startup/Configuration")
        api(prostagma, "POST", "/Startup/Configuration", {"UICulture": "en-US", "MetadataCountryCode": "US", "PreferredMetadataLanguage": "en"})
        api(prostagma, "GET", "/Startup/User")
        status, _ = api(prostagma, "POST", "/Startup/User", {"Name": "carter", "Password": "${adminPassword}"})
        assert status < 300, status
        status, _ = api(prostagma, "POST", "/Startup/Complete")
        assert status < 300, status
        status, session = login(prostagma, "carter", "${adminPassword}")
        assert status == 200, (status, session)
        token = session["AccessToken"]
        admin_id = session["User"]["Id"]

        # A library that asks for metadata next to the media, and metrics, which
        # Caddy must hide; both take effect at the next start.
        status, _ = api(prostagma, "POST", "/Library/VirtualFolders?name=Movies&collectionType=movies&refreshLibrary=false",
            {"LibraryOptions": {"SaveLocalMetadata": True, "SaveSubtitlesWithMedia": True, "PathInfos": [{"Path": "/mnt/truenas/media/movies"}]}}, token=token)
        assert status < 300, status
        _, system = api(prostagma, "GET", "/System/Configuration", token=token)
        system["EnableMetrics"] = True
        status, _ = api(prostagma, "POST", "/System/Configuration", system, token=token)
        assert status < 300, status

        prostagma.succeed("systemctl restart jellyfin.service")
        wait_for_jellyfin()

    with subtest("settings are put back on every start"):
        _, network = api(prostagma, "GET", "/System/Configuration/network", token=token)
        assert sorted(network["KnownProxies"]) == ["127.0.0.1", "::1"], network["KnownProxies"]
        assert sorted(network["LocalNetworkSubnets"]) == sorted(local_subnets), network["LocalNetworkSubnets"]
        assert network["EnableRemoteAccess"] is True, network
        _, folders = api(prostagma, "GET", "/Library/VirtualFolders", token=token)
        options = folders[0]["LibraryOptions"]
        assert options["SaveLocalMetadata"] is False and options["SaveSubtitlesWithMedia"] is False, options

    with subtest("Jellyfin sees only its own data and, read-only, its libraries"):
        ns = "nsenter -t $(systemctl show -p MainPID --value jellyfin.service) -m --"
        prostagma.fail(f"{ns} test -e /mnt/truenas/vm-data/plex/secret")
        prostagma.fail(f"{ns} test -e /mnt/truenas/immich")
        prostagma.fail(f"{ns} test -e /srv/apps/secret")
        for path in ["/var/lib/copyparty/secret", "/run/copyparty/copyparty.conf", "/run/tailscale/tailscaled.sock"]:
            prostagma.fail(f"{ns} test -e {path}")

    with subtest("Jellyfin cannot see or signal other apps processes"):
        other = prostagma.succeed("systemctl show -p MainPID --value apps-stand-in.service").strip()
        prostagma.succeed(f"kill -0 {other}")
        prostagma.fail(f"nsenter -t $(systemctl show -p MainPID --value jellyfin.service) -p -m -- kill -0 {other}")
        prostagma.fail(f"{ns} touch /mnt/truenas/media/movies/probe")
        prostagma.succeed(f"{ns} touch /mnt/truenas/vm-data/jellyfin/probe")

    with subtest("Jellyfin opens connections only to the internet"):
        def inside(url):
            return f"sh -c 'echo $$ > /sys/fs/cgroup/system.slice/jellyfin.service/cgroup.procs && exec curl -sS -m 5 -o /dev/null {url}'"
        prostagma.succeed("curl -sS -m 5 -o /dev/null http://127.0.0.1:9999/")
        prostagma.fail(inside("http://127.0.0.1:9999/"))
        prostagma.fail(inside(f"http://{lan}:443/"))
        prostagma.succeed(inside(f"http://{client_address}:8080/"))

    with subtest("accounts"):
        _, admin = api(prostagma, "GET", f"/Users/{admin_id}", token=token)
        policy = admin["Policy"] | {"EnableRemoteAccess": False, "IsHidden": True}
        status, _ = api(prostagma, "POST", f"/Users/{admin_id}/Policy", policy, token=token)
        assert status < 300, status

        status, family = api(prostagma, "POST", "/Users/New", {"Name": "family", "Password": "${familyPassword}"}, token=token)
        assert status == 200, (status, family)
        policy = family["Policy"] | {
            "IsHidden": True,
            "LoginAttemptsBeforeLockout": -1,
            "EnableContentDeletion": False,
            "EnableSubtitleManagement": False,
            "EnableLiveTvManagement": False,
            "EnableRemoteControlOfOtherUsers": False,
        }
        status, _ = api(prostagma, "POST", f"/Users/{family['Id']}/Policy", policy, token=token)
        assert status < 300, status

    with subtest("everyone hears English audio, whichever track a file marks as default"):
        configuration = family["Configuration"] | {"AudioLanguagePreference": "rus", "PlayDefaultAudioTrack": True}
        status, _ = api(prostagma, "POST", f"/Users/{family['Id']}/Configuration", configuration, token=token)
        assert status < 300, status
        prostagma.succeed("systemctl restart jellyfin.service")
        wait_for_jellyfin()
        for user_id in [admin_id, family["Id"]]:
            _, user = api(prostagma, "GET", f"/Users/{user_id}", token=token)
            configuration = user["Configuration"]
            assert configuration.get("AudioLanguagePreference") == "eng", configuration
            assert configuration["PlayDefaultAudioTrack"] is False, configuration

    with subtest("only Jellyfin's HTTPS site is reachable from the internet"):
        crt = prostagma.succeed("cat /var/lib/acme/.minica/cert.pem")
        client.succeed(f"cat > /tmp/root.crt <<'EOF'\n{crt}\nEOF")
        client.wait_until_succeeds(f"curl -sf {through_caddy} {public}/System/Info/Public")
        for path in ["/metrics", "/Metrics"]:
            status, _ = from_internet("GET", path)
            assert status == 404, (path, status)
        assert api(prostagma, "GET", "/metrics")[0] == 200
        _, users = from_internet("GET", "/Users/Public")
        assert users == [], users
        client.fail(f"curl -sS -m 5 http://{lan}:8096/")
        client.fail(f"curl -sS -m 5 http://{lan}:80/")

    with subtest("family log in from the internet, admins only from home or the tailnet"):
        status, _ = login(client, "family", "${familyPassword}", base=public, args=through_caddy)
        assert status == 200, status
        status, _ = login(client, "carter", "${adminPassword}", base=public, args=through_caddy)
        assert status == 403, status
        # A client cannot pass for a LAN address: Caddy replaces the header.
        status, _ = login(client, "carter", "${adminPassword}", base=public, args=f"{through_caddy} -H 'X-Forwarded-For: 192.168.4.10'")
        assert status == 403, status
        # Serve's path: loopback, carrying the tailnet address.
        status, _ = login(prostagma, "carter", "${adminPassword}", args="-H 'X-Forwarded-For: 100.100.1.1'")
        assert status == 200, status
        status, _ = login(prostagma, "carter", "${adminPassword}", args="-H 'X-Forwarded-For: 203.0.113.5'")
        assert status == 403, status

    with subtest("neither the access log nor the journal keeps tokens"):
        leak = "?api_key=LEAKCHECK1", "-H 'X-Emby-Token: LEAKCHECK2' -H 'X-Emby-Authorization: LEAKCHECK3'"
        lines = int(prostagma.succeed(f"wc -l < {access_log}"))
        from_internet("GET", f"/System/Info/Public{leak[0]}", args=leak[1])
        prostagma.wait_until_succeeds(f"test $(wc -l < {access_log}) -gt {lines}")
        # An upstream error goes to the journal with the request.
        prostagma.succeed("systemctl stop jellyfin.service")
        status, _ = from_internet("GET", f"/System/Info/Public{leak[0]}", args=leak[1])
        assert status == 502, status
        prostagma.wait_until_succeeds("journalctl -u caddy | grep -q 'dial tcp 127.0.0.1:8096'")
        prostagma.fail(f"grep -q LEAKCHECK {access_log}")
        prostagma.fail("journalctl -o cat | grep -q LEAKCHECK")
        prostagma.succeed("systemctl start jellyfin.service")
        wait_for_jellyfin()

    with subtest("only US addresses reach the site"):
        reachable = f"curl -sf -m 5 -o /dev/null {through_caddy} {public}/System/Info/Public"
        listed = "ipset list jellyfin-countries"
        prostagma.fail(f"{listed} | grep -q 203.0.113")
        client.succeed(reachable)

        publish_countries(("198.51.100.0", "198.51.100.255", "DE"), ("192.0.2.0", "192.0.2.255", "US"))
        assert update_countries()
        client.fail(reachable)

        # A list too small to be real, or none at all, leaves the last good one
        # in place.
        publish_countries(*us_list)
        assert update_countries()
        client.succeed(reachable)
        publish_countries(("192.0.2.0", "192.0.2.15", "US"))
        assert update_countries()
        prostagma.succeed("journalctl -u jellyfin-countries | grep -q 'only 16 US addresses'")
        client.succeed(reachable)
        client.succeed("rm /var/www/countries.csv.gz")
        assert update_countries()
        client.succeed(reachable)

        # At boot the set starts empty and is filled from the copy on disk,
        # without waiting for the download.
        prostagma.succeed("ipset flush jellyfin-countries")
        client.fail(reachable)
        assert update_countries()
        client.succeed(reachable)

        # Two months without a good list, or no list at all, fails the unit.
        cached = "/var/lib/jellyfin-countries/us.list"
        prostagma.succeed(f"touch -d '61 days ago' {cached}")
        assert not update_countries()
        client.succeed(reachable)
        prostagma.succeed(f"rm {cached}")
        prostagma.succeed("ipset flush jellyfin-countries")
        assert not update_countries()
        client.fail(reachable)

        publish_countries(*us_list)
        assert update_countries()
        client.succeed(reachable)

    with subtest("repeated failed logins ban the address, without locking the account"):
        # Spellings Jellyfin routes to the same login but that differ in the log.
        for path in ["/Users/AuthenticateByName/", "/users/authenticate%42yname"] * 3:
            client.execute(f"curl -s -m 5 -o /dev/null {through_caddy} -H 'Authorization: {auth}' -H 'Content-Type: application/json' --data '{{\"Username\":\"family\",\"Pw\":\"wrong\"}}' {public}{path}")
        prostagma.wait_until_succeeds(f"fail2ban-client status jellyfin | grep -q {client_address}", timeout=60)
        client.fail(f"curl -sS -m 5 {through_caddy} {public}/System/Info/Public")
        status, _ = login(prostagma, "family", "${familyPassword}")
        assert status == 200, status
  '';
}

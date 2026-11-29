# The server healthcheck: every few minutes the host pings healthchecks.io,
# with the names of its failed units when there are any. `hc` stands in for
# healthchecks.io and records each ping.
let
  pingUrl = "http://hc:8000/0f0e0d0c-0b0a-4908-8706-050403020100";
in
{
  name = "healthcheck";

  nodes = {
    server =
      { lib, pkgs, ... }:
      {
        imports = [ ../modules/nixos/healthcheck.nix ];
        dotfiles.healthcheck = {
          enable = true;
          urlFile = pkgs.writeText "ping-url" pingUrl;
        };
        dotfiles.fnox.secrets = lib.mkForce { };
        # The test pings faster than systemd's default start limit allows.
        systemd.services.healthcheck.startLimitIntervalSec = 0;
        # Restarts forever, so it never reaches failed.
        systemd.services.loops = {
          startLimitIntervalSec = 0;
          serviceConfig = {
            ExecStart = "${pkgs.coreutils}/bin/false";
            Restart = "always";
            RestartSec = 1;
          };
        };
        systemd.services.breaks = {
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.coreutils}/bin/false";
          };
        };
      };

    hc =
      { pkgs, ... }:
      {
        networking.firewall.allowedTCPPorts = [ 8000 ];
        systemd.services.hc-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${pkgs.python3.interpreter} ${pkgs.writeText "hc.py" ''
            import http.server, json

            class Ping(http.server.BaseHTTPRequestHandler):
                def record(self):
                    length = int(self.headers.get("Content-Length") or 0)
                    body = self.rfile.read(length).decode()
                    with open("/tmp/pings", "a") as f:
                        f.write(json.dumps({"method": self.command, "path": self.path, "body": body}) + "\n")
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"OK")

                do_GET = do_POST = do_HEAD = record

            http.server.HTTPServer(("0.0.0.0", 8000), Ping).serve_forever()
          ''}";
        };
      };
  };

  testScript = ''
    import json

    def pings():
        return [json.loads(line) for line in hc.succeed("cat /tmp/pings 2>/dev/null || true").splitlines()]

    def ping_now():
        before = len(pings())
        server.succeed("systemctl start healthcheck.service")
        hc.wait_until_succeeds(f"test $(wc -l < /tmp/pings) -gt {before}")
        return pings()[-1]

    start_all()
    hc.wait_for_unit("hc-stand-in.service")
    server.wait_for_unit("multi-user.target")

    with subtest("the timer pings on its own"):
        server.succeed("systemctl is-active healthcheck.timer")
        hc.wait_until_succeeds("test -s /tmp/pings", timeout=300)

    with subtest("a healthy host sends a success ping"):
        last = ping_now()
        assert last["path"] == "/0f0e0d0c-0b0a-4908-8706-050403020100", last

    with subtest("a failed unit is reported by name"):
        server.fail("systemctl start breaks.service")
        last = ping_now()
        assert last["path"] == "/0f0e0d0c-0b0a-4908-8706-050403020100/fail", last
        assert "breaks.service" in last["body"], last

    with subtest("clearing the failure sends success again"):
        server.succeed("systemctl reset-failed breaks.service")
        last = ping_now()
        assert last["path"] == "/0f0e0d0c-0b0a-4908-8706-050403020100", last

    with subtest("a unit that keeps restarting is reported"):
        server.succeed("systemctl start loops.service")
        ping_now()
        server.sleep(5)
        last = ping_now()
        assert last["path"] == "/0f0e0d0c-0b0a-4908-8706-050403020100/fail", last
        assert "loops.service" in last["body"], last
        server.succeed("systemctl stop loops.service")
        server.sleep(1)
        ping_now()
        last = ping_now()
        assert last["path"] == "/0f0e0d0c-0b0a-4908-8706-050403020100", last
  '';
}

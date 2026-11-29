# eltoro starts the "Jellyfin from outside" workflow on a timer, since GitHub
# runs scheduled workflows hours late. `api` stands in for GitHub's API and
# records each request.
let
  token = "github_pat_test0123456789";
in
{
  name = "jellyfin-outside";

  nodes = {
    server =
      { lib, pkgs, ... }:
      {
        imports = [ ../modules/nixos/jellyfin-outside.nix ];
        dotfiles.jellyfinOutside = {
          enable = true;
          tokenFile = "${pkgs.writeText "token" token}";
          apiUrl = "http://api:8000";
        };
        dotfiles.fnox.secrets = lib.mkForce { };
      };

    api =
      { pkgs, ... }:
      {
        networking.firewall.allowedTCPPorts = [ 8000 ];
        systemd.services.api-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${pkgs.python3.interpreter} ${pkgs.writeText "api.py" ''
            import http.server, json, os

            class Api(http.server.BaseHTTPRequestHandler):
                def do_POST(self):
                    length = int(self.headers.get("Content-Length") or 0)
                    body = self.rfile.read(length).decode()
                    with open("/tmp/requests", "a") as f:
                        f.write(json.dumps({"path": self.path, "auth": self.headers.get("Authorization"), "body": body}) + "\n")
                    code = int(open("/tmp/code").read()) if os.path.exists("/tmp/code") else 204
                    self.send_response(code)
                    self.end_headers()

            http.server.HTTPServer(("0.0.0.0", 8000), Api).serve_forever()
          ''}";
        };
      };
  };

  testScript = ''
    import json

    def requests():
        return [json.loads(line) for line in api.succeed("cat /tmp/requests 2>/dev/null || true").splitlines()]

    start_all()
    api.wait_for_unit("api-stand-in.service")
    server.wait_for_unit("multi-user.target")

    with subtest("the timer runs at 7 and 37 past the hour"):
        out = server.succeed("systemctl show -p TimersCalendar jellyfin-outside.timer")
        assert "*-*-* *:07,37:00" in out, out

    with subtest("a run starts the workflow on main"):
        server.succeed("systemctl start jellyfin-outside.service")
        last = requests()[-1]
        assert last["path"] == "/repos/carterworks/Dotfiles/actions/workflows/jellyfin-outside.yml/dispatches", last
        assert last["auth"] == "Bearer ${token}", last
        assert json.loads(last["body"]) == {"ref": "main"}, last

    with subtest("a refused token fails the unit"):
        api.succeed("echo 401 > /tmp/code")
        server.fail("systemctl start jellyfin-outside.service")
        api.succeed("rm /tmp/code")
        server.succeed("systemctl start jellyfin-outside.service")

    # The outside check alerts on missing pings after its grace; failing here
    # would alert through the host's check at once.
    with subtest("an outage at GitHub leaves the unit alone"):
        api.succeed("echo 503 > /tmp/code")
        server.succeed("systemctl start jellyfin-outside.service")
        api.succeed("rm /tmp/code")
  '';
}

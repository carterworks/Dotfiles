{
  config,
  lib,
  pkgs,
  ...
}:

let
  home = config.home.homeDirectory;
  inherit (pkgs) opencode2;
  t3 = pkgs.t3code-cli;

  opencode2Port = 49374;
  # Keep the port: paired clients are bound to the origin and would all have to pair again.
  t3Port = 3773;

  opencode2Args = [
    "serve"
    "--service"
    "--hostname"
    "0.0.0.0"
    "--port"
    (toString opencode2Port)
  ];
  # Clients start their own detached server, which makes this one exit; take it over first.
  opencode2Service = pkgs.writeShellScript "opencode2-service" ''
    ${opencode2}/bin/opencode2 service stop || true
    exec ${opencode2}/bin/opencode2 ${lib.escapeShellArgs opencode2Args}
  '';
  t3Args = [
    "serve"
    "--mode"
    "web"
    "--host"
    "127.0.0.1"
    "--port"
    (toString t3Port)
    "--no-browser"
  ];

  mkSystemdService = description: executable: args: {
    Unit = {
      Description = description;
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${executable} ${lib.concatStringsSep " " args}";
      WorkingDirectory = home;
      Restart = "always";
      RestartSec = "5s";
    };
    Install.WantedBy = [ "default.target" ];
  };

  mkLaunchdAgent = name: executable: args: {
    enable = true;
    domain = "gui";
    config = {
      LimitLoadToSessionType = "Aqua";
      ProgramArguments = [
        "${lib.getExe pkgs.bashInteractive}"
        "--login"
        "-c"
        "exec ${lib.escapeShellArgs ([ executable ] ++ args)}"
      ];
      WorkingDirectory = home;
      KeepAlive = true;
      ProcessType = "Background";
      RunAtLoad = true;
      StandardOutPath = "${home}/Library/Logs/${name}.log";
      StandardErrorPath = "${home}/Library/Logs/${name}.error.log";
    };
  };

  t3pair = pkgs.writeShellApplication {
    name = "t3pair";
    text = ''
      if command -v tailscale >/dev/null 2>&1; then
        exec ${t3}/bin/t3 pair --tailscale --tailscale-serve-port 9443 "$@"
      fi
      exec ${t3}/bin/t3 pair "$@"
    '';
  };
in
{
  home.packages = [ t3pair ];
  systemd.user.services.opencode2 = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
    mkSystemdService "OpenCode 2 background server" opencode2Service [ ]
  );
  systemd.user.services.t3 = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
    mkSystemdService "T3 Code background server" "${t3}/bin/t3" t3Args
  );

  launchd.agents.opencode2 = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    mkLaunchdAgent "opencode2" opencode2Service [ ]
  );
  launchd.agents.t3 = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    mkLaunchdAgent "t3" "${t3}/bin/t3" t3Args
  );
}

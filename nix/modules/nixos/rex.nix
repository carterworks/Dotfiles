{
  config,
  inputs,
  lib,
  ...
}:

let
  inherit (config.dotfiles.rex) user tailnet;
in
{
  options.dotfiles.rex.user = lib.mkOption {
    type = lib.types.str;
    default = "carter";
    description = "The account whose personal Rex server runs from boot.";
  };

  options.dotfiles.rex.tailnet = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Whether the server also listens on the host's tailnet addresses, port 7297,
      through the system tailscaled. Rex admits only the node's owner, so a
      tagged node, which has no owner, must turn this off.
    '';
  };

  config = {
    # Lingering keeps the personal server, and every session on it, running
    # while the account is logged out.
    users.users.${user}.linger = true;

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.mkIf tailnet [ 7297 ];

    home-manager.users.${user} =
      { config, ... }:
      {
        imports = [ inputs.rex.homeManagerModules.default ];

        programs.rex = {
          enable = true;
          config = ../../../rex/init.lua;
          # The guard goes into ~/.ssh/config, which Home Manager writes only
          # with programs.ssh; without it Rex sends xterm-256color, not xterm-rex.
          sshGuard = config.programs.ssh.enable;
        };
        services.rex = {
          enable = true;
          # Serves on the host's tailnet addresses through the system
          # tailscaled rather than a second, embedded tsnet node.
          extraListen = lib.optional tailnet "tailnet://:7297";
        };
      };
  };
}

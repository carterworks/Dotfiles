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
    users.users.${user}.linger = true;

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.mkIf tailnet [ 7297 ];

    home-manager.users.${user} =
      { config, ... }:
      {
        imports = [ inputs.rex.homeManagerModules.default ];

        programs.rex = {
          enable = true;
          config = ../../../rex/init.lua;
          sshGuard = config.programs.ssh.enable;
        };
        services.rex = {
          enable = true;
          extraListen = lib.optional tailnet "tailnet://:7297";
        };
      };
  };
}

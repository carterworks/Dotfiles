{
  config,
  inputs,
  lib,
  ...
}:

let
  inherit (config.dotfiles.rex) user;
in
{
  options.dotfiles.rex.user = lib.mkOption {
    type = lib.types.str;
    default = "carter";
    description = "The account whose personal Rex server runs from boot.";
  };

  config = {
    # Lingering keeps the personal server, and every session on it, running
    # while the account is logged out.
    users.users.${user}.linger = true;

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
        services.rex.enable = true;
      };
  };
}

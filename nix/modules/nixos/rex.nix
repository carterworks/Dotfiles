{ inputs, ... }:

{
  # Lingering keeps the personal server, and every session on it, running
  # while carter is logged out.
  users.users.carter.linger = true;

  home-manager.users.carter =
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
}

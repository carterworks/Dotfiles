{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:

{
  imports = [
    (modulesPath + "/virtualisation/proxmox-lxc.nix")
    ./healthcheck.nix
  ];

  dotfiles.healthcheck.enable = true;
  dotfiles.status.branch = "release";

  proxmoxLXC.manageHostName = true;

  home-manager.users.root = ../home/root.nix;

  environment.systemPackages = with pkgs; [
    nfs-utils
    nodejs_latest
  ];

  system.autoUpgrade = lib.mkIf (config.dotfiles.binaryCache.publicKey != null) {
    enable = true;
    flake = "github:carterworks/dotfiles/release#${config.networking.hostName}";
    upgrade = false;
    dates = "04:30";
    randomizedDelaySec = "30min";
  };
}

{
  config,
  fleet,
  inputs,
  lib,
  pkgs,
  self,
  ...
}:

let
  inherit ((import ../../flake.nix).nixConfig) extra-substituters extra-trusted-public-keys;
  rawRev = self.rev or (lib.removeSuffix "-dirty" (self.dirtyRev or ""));
  statusRev = if rawRev == "" then null else rawRev;
in
{
  options.dotfiles.status = {
    host = lib.mkOption {
      type = lib.types.str;
      default = if pkgs.stdenv.hostPlatform.isDarwin then "mac" else config.networking.hostName;
    };
    branch = lib.mkOption {
      type = lib.types.str;
      default = "main";
    };
  };

  config = {
    nixpkgs.config.allowUnfree = true;
    nixpkgs.overlays = [ (import ../packages/overlay.nix { inherit inputs; }) ];

    system.configurationRevision = self.rev or self.dirtyRev or null;

    environment.etc."dotfiles-status.json".text = builtins.toJSON {
      host = config.dotfiles.status.host;
      branch = config.dotfiles.status.branch;
      rev = statusRev;
      dirty = !(self ? rev);
    };

    # Puts the CLI of the Rex server a terminal runs in back in front of the
    # fixed PATH that NixOS and nix-darwin set at each shell start.
    environment.interactiveShellInit = ''
      if [ -n "$REX_BIN_DIR" ]; then
        export PATH="$REX_BIN_DIR:$PATH"
      fi
    '';

    environment.systemPackages = with pkgs; [
      age
      btop
      curl
      fastfetch
      fd
      fff-mcp
      fleet-status
      fnox
      jq
      ripgrep
      wakeonlan
      wget
    ];

    nix.settings = {
      # Setting substituters replaces NixOS's default, and nixConfig lists only the extras.
      substituters = [ "https://cache.nixos.org" ] ++ extra-substituters;
      trusted-public-keys = extra-trusted-public-keys;
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = false;
      backupFileExtension = "hm-backup";
      extraSpecialArgs = { inherit fleet inputs; };
    };
  };
}

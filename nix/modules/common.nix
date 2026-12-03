{
  fleet,
  inputs,
  pkgs,
  ...
}:

let
  inherit ((import ../../flake.nix).nixConfig) extra-substituters extra-trusted-public-keys;
in
{
  nixpkgs.config.allowUnfree = true;
  nixpkgs.overlays = [ (import ../packages/overlay.nix { inherit inputs; }) ];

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
    fd
    fff-mcp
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
}

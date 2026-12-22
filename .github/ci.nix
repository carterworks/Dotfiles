let
  flake = builtins.getFlake (toString ../.);
  pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  inherit (import ../flake.nix) nixConfig;
in
{
  nixConf = ''
    extra-substituters = ${toString nixConfig.extra-substituters}
    extra-trusted-public-keys = ${toString nixConfig.extra-trusted-public-keys}
  '';
  checks = pkgs.linkFarm "checks" flake.checks.x86_64-linux;
  mac = flake.darwinConfigurations.Carters-MacBook-Pro.system;
}

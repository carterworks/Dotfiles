{ config, lib, ... }:

let
  inherit (import ../../lib/fleet.nix) tailnetDomain;
  publicKey = config.dotfiles.binaryCache.publicKey;
in
{
  options.dotfiles.binaryCache.publicKey = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    description = "Public key from `attic cache info fleet`. The cache stays off while this is null; see docs/binary-cache.md.";
    default = "fleet:FxyZ66qA3l/VyllFphclDlUz1qULGhYdDaXjWHeg+MU=";
  };

  config = lib.mkIf (publicKey != null) {
    nix.settings = {
      substituters = [ "http://prostagma.${tailnetDomain}:8199/fleet" ];
      trusted-public-keys = [ publicKey ];
      connect-timeout = 5;
      stalled-download-timeout = 30;
      fallback = true;
    };
  };
}

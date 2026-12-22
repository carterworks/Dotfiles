{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dotfiles.fnox;
  unitName = name: "fnox-secret-${name}";
  root = "/run/secrets";
  directories =
    path:
    let
      parts = lib.init (lib.splitString "/" (lib.removePrefix "${root}/" path));
    in
    map (n: lib.concatStringsSep "/" ([ root ] ++ lib.take n parts)) (lib.range 0 (lib.length parts));
in
{
  options.dotfiles.fnox = {
    file = lib.mkOption {
      type = lib.types.path;
      default = ../../../secrets/fnox.toml;
      description = "fnox config whose age-encrypted values are decrypted with this host's SSH host key.";
    };
    secrets = lib.mkOption {
      default = { };
      description = "Secrets decrypted, each by its own unit, into files on /run before the units that require them.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption { type = lib.types.strMatching "/run/secrets(/[^/.][^/]*)+"; };
            file = lib.mkOption {
              type = lib.types.path;
              default = cfg.file;
              defaultText = lib.literalExpression "config.dotfiles.fnox.file";
              description = "fnox config holding this secret, for one that lives with another flake's code.";
            };
            owner = lib.mkOption {
              type = lib.types.str;
              default = "root";
            };
            group = lib.mkOption {
              type = lib.types.str;
              default = "root";
            };
            mode = lib.mkOption {
              type = lib.types.str;
              default = "0400";
            };
            requiredBy = lib.mkOption { type = lib.types.listOf lib.types.str; };
          };
        }
      );
    };
  };

  config.systemd.services = lib.mapAttrs' (
    name: secret:
    lib.nameValuePair (unitName name) {
      description = "Decrypt the ${name} secret";
      inherit (secret) requiredBy;
      before = secret.requiredBy;
      path = [ pkgs.fnox ];
      environment = {
        # Keeps root's own fnox settings out.
        FNOX_CONFIG_DIR = "/var/empty";
        FNOX_AGE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        set -o pipefail
        install -d -m 0700 -o root -g root ${lib.escapeShellArgs (directories secret.path)}
        tmp=$(mktemp ${lib.escapeShellArg "${secret.path}.XXXXXX"})
        trap 'rm -f "$tmp"' EXIT
        fnox --no-daemon --non-interactive --if-missing error -c ${secret.file} get ${lib.escapeShellArg name} \
          | base64 -d > "$tmp"
        chown ${lib.escapeShellArg "${secret.owner}:${secret.group}"} "$tmp"
        chmod ${secret.mode} "$tmp"
        mv -f "$tmp" ${lib.escapeShellArg secret.path}
      '';
      postStop = "rm -f ${lib.escapeShellArg secret.path}";
    }
  ) cfg.secrets;
}

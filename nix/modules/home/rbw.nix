{
  config,
  lib,
  pkgs,
  ...
}:

let
  graphical =
    if pkgs.stdenv.hostPlatform.isDarwin then
      lib.getExe pkgs.pinentry_mac
    else
      lib.getExe pkgs.pinentry-qt;

  pinentry = pkgs.writeShellApplication {
    name = "rbw-pinentry";
    runtimeInputs = [ pkgs.coreutils ];
    runtimeEnv = {
      RBW_PINENTRY_TERMINAL = lib.getExe pkgs.pinentry-curses;
      RBW_PINENTRY_TERMINFO = "${config.home.profileDirectory}/share/terminfo";
      RBW_PINENTRY_GRAPHICAL = graphical;
    };
    text = builtins.readFile ../../../rbw/rbw-pinentry;
  };

  unlockFile = pkgs.writeShellApplication {
    name = "rbw-unlock-file";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.rbw
    ];
    text = builtins.readFile ../../../rbw/rbw-unlock-file;
  };

  # rbw stops its agent, locking the vault, whenever its config changes. A
  # store path would change with every nixpkgs bump, so point rbw at a link
  # whose path never changes.
  pinentryLink = ".local/libexec/rbw-pinentry";
  pinentryPath = "${config.home.homeDirectory}/${pinentryLink}";
  # Seconds without any rbw command before the agent forgets the keys.
  lockTimeout = 7200;
in
{
  home.packages = [
    pkgs.rbw
    unlockFile
  ];

  home.file.${pinentryLink}.source = lib.getExe pinentry;

  # Home Manager's programs.rbw would put the account email in this public
  # repository, so set only the other keys and leave the email to `rbw config
  # set email`, which survives here because nothing links over config.json.
  home.activation.rbwConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    rbwConfig="$(${lib.getExe pkgs.rbw} config show 2>/dev/null || echo '{}')"
    if [ "$(${lib.getExe pkgs.jq} -r .pinentry <<<"$rbwConfig")" != ${lib.escapeShellArg pinentryPath} ]; then
      run ${lib.getExe pkgs.rbw} config set pinentry ${lib.escapeShellArg pinentryPath} \
        || warnEcho "rbw: could not set pinentry"
    fi
    if [ "$(${lib.getExe pkgs.jq} -r .lock_timeout <<<"$rbwConfig")" != ${toString lockTimeout} ]; then
      run ${lib.getExe pkgs.rbw} config set lock_timeout ${toString lockTimeout} \
        || warnEcho "rbw: could not set lock_timeout"
    fi
  '';
}

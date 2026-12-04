# Agent harnesses each need their own logins, so they run only on the
# workstations (scylla and the Mac). Returns the harness packages a host
# installs; the check asserts the servers' lists are empty.
{ lib }:

let
  harnesses = [
    "amp-cli"
    "claude-code"
    "codex"
    "copilot-cli"
    "crush"
    "cursor-agent"
    "gemini-cli"
    "github-copilot-cli"
    "opencode"
    "qwen-code"
    "t3code"
    "t3code-cli"
  ];
  name = package: package.pname or (lib.getName package);
  homePackages =
    config:
    lib.concatMap (user: user.home.packages or [ ]) (lib.attrValues (config.home-manager.users or { }));
  userPackages = config: lib.concatMap (user: user.packages) (lib.attrValues config.users.users);
in
config:
lib.filter (package: lib.elem (name package) harnesses) (
  config.environment.systemPackages ++ userPackages config ++ homePackages config
)

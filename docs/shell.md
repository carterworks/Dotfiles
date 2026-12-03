# Shell

Every account's login shell is bash, which is what agents expect: Claude Code,
Codex and the rest run their commands in the login shell, and an agent that
logs in over SSH gets the same. Fish is the interactive shell, started by
each terminal you type in ([why not change the login shell](https://tim.siosm.fr/blog/2023/12/22/dont-change-defaut-login-shell/)).

| Starts Fish | Where |
| --- | --- |
| Ghostty | `programs.ghostty.settings.command` in `nix/modules/home/workstation.nix` |
| Zed's terminal | `programs.zed-editor.userSettings.terminal.shell` in the same file |
| Zellij | `programs.zellij.settings.default_shell` in the same file, and in `nix/modules/home/root.nix` for root on the servers |
| Rex (Mac) | `Workspace.terminalStartupCommand` in `nix/hosts/carters-macbook-pro/default.nix` |
| Rex server on scylla | The saved host's startup command in Rex for Mac, set by hand ([Rex](rex.md#linux-servers)); otherwise bash |

Anything else that opens a shell, such as T3 Code's terminal, an SSH session
or `nix develop`, starts bash; type `fish` there.

## Login shells

| Host | Account | Login shell |
| --- | --- | --- |
| scylla, prostagma | carter | NixOS's default bash |
| eltoro | root, `hermes` | bash (`nix/hosts/eltoro/default.nix`) |
| The Mac | cmcbride | Nix's bash 5, set once with `chsh` ([Rollout, stage 8](rollout.md#8-fish-in-terminals-bash-for-logins)); `environment.shells` in `nix/hosts/carters-macbook-pro/default.nix` allows it |

macOS's own `/bin/bash` is 3.2, so the Mac uses Nix's. nix-darwin changes an
account's shell only for accounts it creates (`users.knownUsers`), which the
Mac's existing account is not, hence `chsh`.

On the workstations, Home Manager writes `~/.profile`, `~/.bash_profile` and
`~/.bashrc` (`programs.bash` in `nix/modules/home/workstation.nix`). They set
the environment and `PATH`, including `~/.local/bin`, plus history and
completion for the rare interactive bash. `home.shell.enableBashIntegration =
false` keeps zoxide's `cd`, eza's `ls`, Starship, Atuin and direnv out of bash,
so agents run plain commands. On the Mac, `~/.profile` also moves the entries
Apple's `path_helper` puts first (`/usr/bin` and the rest of `/etc/paths`)
back behind Nix's, which nested login shells would otherwise lose. The
Mac's agent LaunchAgents start through `bash --login` for the same `PATH`
(`mkLaunchdAgent` in `nix/modules/home/agent-daemons.nix`).

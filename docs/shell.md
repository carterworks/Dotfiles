# Shell

Fish is the interactive shell, started by each terminal you type in, while
each account keeps its login shell ([why not change the login shell](https://tim.siosm.fr/blog/2023/12/22/dont-change-defaut-login-shell/)).

| Starts Fish | Where |
| --- | --- |
| Ghostty | `programs.ghostty.settings.command` in `nix/modules/home/workstation.nix` |
| Zed's terminal | `programs.zed-editor.userSettings.terminal.shell` in the same file |
| Zellij | `programs.zellij.settings.default_shell` in the same file, and in `nix/modules/home/root.nix` for root on the servers |
| Rex (Mac) | `Workspace.terminalStartupCommand` in `nix/hosts/carters-macbook-pro/default.nix` |
| Rex server on scylla | The saved host's startup command in Rex for Mac, set by hand ([Rex](rex.md#linux-servers)); otherwise bash |

Anything else that opens a shell, such as T3 Code's terminal, an SSH session
or `nix develop`, starts bash; type `fish` there.

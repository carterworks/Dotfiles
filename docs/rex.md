# Rex

## macOS client

`nix/packages/rex-client.nix` installs `Rex.app` from the public stable DMG.
`./update --apply` reads the stable Sparkle feed
(`https://blob.superlogical.com/public/rex-app/stable/appcast.xml`) and bumps
the version and hash like any other package. The app runs from the read-only
Nix store, so `nix/hosts/carters-macbook-pro/default.nix` turns off Sparkle's
own update checks.

New local terminals launch zsh using the same Nix executable as Ghostty,
without changing the account's login shell. This is managed in
`nix/hosts/carters-macbook-pro/default.nix` through Rex's macOS preference
`Workspace.terminalStartupCommand`, not through `init.lua`. It applies to
new local tabs and splits; existing terminals and remote hosts are unchanged.

On the workstations (Scylla and the Mac), interactive Fish, Bash, and Zsh
startup restores a nonempty `REX_BIN_DIR` to the front of `PATH` after Nix's
shell initialization. This keeps the CLI matched to its server without adding
empty path entries outside Rex. The servers run no Rex and go without it. See the
[upstream PATH guidance](https://www.superlogical.com/rex/docs/automate/cli#path).

## Configuration

`rex/init.lua` preserves Rex's defaults and is linked to
`~/.config/rex/init.lua` by Home Manager. Edit that file to customize Rex using the
[configuration guide](https://www.superlogical.com/rex/docs/customize/config).
If `XDG_CONFIG_HOME` or `REX_CONFIG` is set, Rex may read a different path.

Validate changes with `rex config check`, then apply them with
`rex config reload` on the machine running the server. Rex does not watch
the file for changes.

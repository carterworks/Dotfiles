# Hyprland + Miasma sidebar

Hyprland uses its built-in **scrolling** layout: windows occupy columns on a
horizontal strip. Quickshell provides the sidebar (favorites, windows, other
spaces as folders, audio, media controls, system tray, notifications) and a
backdrop tinted for the current space. `quickshell/Spaces.qml` names the spaces.

Quickshell's PipeWire service does not expose port and profile selection, so
the audio panel has none; use `wpctl` for those.

## Activate

From the repository root, run `./install`. This links the configuration and
activates the NixOS generation. Save your work, log out, and choose
**Hyprland (uwsm-managed)** at the login screen. Choose the UWSM session, not the
plain Hyprland session: UWSM manages the sidebar and supporting services.

Plasma remains installed as a fallback. Passwordless autologin starts the
UWSM-managed Hyprland session. No locker or idle-locking service is added.

Shortcuts are in `bindings.lua`, motion in `appearance.lua`, and the session's
packages and services in `../nix/hosts/scylla/hyprland.nix`. KDE's
display/window-management settings do not configure Hyprland; edit the Lua
configuration instead.

## Theme

`dotfiles.desktopTheme` in `nix/modules/home/workstation.nix` selects the theme
(`nix/modules/home/desktop-theme/`); `./install` applies it. Close Obsidian
before applying so it cannot write stale appearance settings back.

`dotfiles.desktopTheme.darkName` adds a dark half. The sidebar sets the system's
light/dark preference at sunrise and sunset (`quickshell/Daylight.qml`), or from
its sun/moon button until the next one:

```sh
quickshell --path ~/.config/quickshell ipc call daylight toggle
```

Most programs follow the preference themselves; the `desktop-theme-switch`
service does it for Helix, btop, GTK, KDE and Hyprland. The sidebar keeps its own
Nord palette in `quickshell/Nord.qml`, whatever theme is selected.

`dotfiles.desktopTheme.zenProfile` points to the existing Zen profile; no new
profile is created and `profiles.ini` is not changed. Set this path for a new
machine, or set it to `null` to leave the browser unmanaged. Home Manager
manages `chrome/userChrome.css` and `user.js` in this profile and stops if
either already exists with different content; do not remove existing custom
settings.

Qt applications keep `QT_QPA_PLATFORMTHEME=kde` for KDE integration.
`kde/kdeglobals` must not pin `[QtQuickRendererSettings] SceneGraphBackend`:
the KDE platform theme applies that setting to every Qt Quick application, and
`software` disables the shaders Vicinae and Quickshell draw with.

## Shell development

Edit `quickshell/*.qml` and reload with Super+Ctrl+R
(`systemctl --user restart quickshell`). The files are symlinked from this
repository, so QML changes need no rebuild. Quickshell prints QML warnings and
errors to the service journal:

```sh
journalctl --user -u quickshell -f
```

Iterate on the audio panel without touching the live sidebar. `qs-preview`
starts a separate Quickshell instance from `quickshell/dev.qml`, waits for the
panel to map, screenshots the focused monitor, and stops the instance:

```sh
qs-preview --crop 345:420:255:45   # prints the screenshot path
qs-preview --keep                  # leave it running; tail -f /tmp/qs-dev.log
```

Because it is a separate process, a broken panel cannot take down
`quickshell.service`. `dev.qml` opens the panel on a short timer (Quickshell
does not map a fullscreen overlay created at startup) and keeps a one-pixel
anchor surface beside it. To attach a QML debugger, run the preview command
directly with `quickshell -p ~/.config/quickshell/dev.qml --debug 1234:1234
--waitfordebug`. The helper needs `grim` and `ffmpeg`; both are already present
on the Hyprland host.

## Troubleshooting

Inside the Hyprland session:

```sh
hyprctl configerrors
systemctl --user status quickshell hyprland-polkit
journalctl --user -u quickshell -b
systemctl --user restart quickshell
```

Screen sharing uses the Hyprland portal; file selection uses KDE's portal.
Verify Discord sharing and Sunshine capture after logging into the real
session. A nested compositor check does not verify those integrations or PAM
wallet unlocking.

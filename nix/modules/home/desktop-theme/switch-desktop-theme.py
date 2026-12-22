"""Give the programs that cannot follow the system's light/dark preference the matching theme.

Ghostty, Zellij, fish, Zed and Vicinae follow it themselves. Helix, btop, GTK
stylesheets, Hyprland and KDE read a fixed file, so that file is swapped here instead.
"""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

KEY = "/org/gnome/desktop/interface/color-scheme"
# Each program's signal for "read your configuration again", by process name.
# Nixpkgs runs Helix from a wrapper, which renames its process.
RELOAD = {r"hx|\.hx-wrapped": "USR1", "btop": "USR2"}


def preferred_mode():
    value = subprocess.run(["dconf", "read", KEY], capture_output=True, text=True, check=True).stdout
    return "dark" if "prefer-dark" in value else "light"


def point(link, target):
    if link.is_symlink() and os.readlink(link) == target:
        return False
    fresh = link.with_name(f".{link.name}.{os.getpid()}")
    fresh.unlink(missing_ok=True)
    fresh.symlink_to(target)
    os.replace(fresh, link)
    return True


def switch_kde(settings, mode):
    path = Path(settings["kdeglobals"])
    before = path.read_bytes() if path.exists() else None
    subprocess.run([sys.executable, settings["applyKde"], str(path),
                    f"{mode['files']}/kde.colors", mode["name"], settings["kdeBase"]], check=True)
    if path.read_bytes() != before:
        subprocess.run(["dbus-send", "--session", "/KGlobalSettings",
                        "org.kde.KGlobalSettings.notifyChange", "int32:0", "int32:0"])


def switch(settings):
    current = Path(settings["current"])
    current.parent.mkdir(parents=True, exist_ok=True)
    # Activation runs this beside the service. Unlocked, the one that read the
    # preference first could finish last and leave the old theme in place.
    with open(current.with_name("lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        mode = settings["modes"][preferred_mode()]
        if point(current, mode["files"]):
            for program, signal in RELOAD.items():
                subprocess.run(["pkill", f"-{signal}", "-u", str(os.getuid()), "-x", program])
            # Not a reload: that would undo what sunshine-display did to the monitors.
            if "HYPRLAND_INSTANCE_SIGNATURE" in os.environ:
                subprocess.run(["hyprctl", "eval",
                                f'local c = dofile("{mode["files"]}/hypr.lua"); hl.config({{ general = {{ col = c }} }})'])
        switch_kde(settings, mode)


def follow(settings):
    watch = subprocess.Popen(["dconf", "watch", KEY], stdout=subprocess.PIPE, text=True)
    # dconf does not say when it is subscribed, and a change before that would be missed.
    time.sleep(0.5)
    switch(settings)
    for line in watch.stdout:
        # A reset of the whole directory names only the directory.
        if line.startswith("/") and KEY.startswith(line.strip()):
            switch(settings)
    sys.exit("dconf watch ended")


if __name__ == "__main__":
    action = follow if sys.argv[2:] == ["--follow"] else switch
    action(json.loads(Path(sys.argv[1]).read_text()))

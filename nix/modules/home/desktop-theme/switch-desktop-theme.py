import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

KEY = "/org/gnome/desktop/interface/color-scheme"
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
    with open(current.with_name("lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        mode = settings["modes"][preferred_mode()]
        if point(current, mode["files"]):
            for program, signal in RELOAD.items():
                subprocess.run(["pkill", f"-{signal}", "-u", str(os.getuid()), "-x", program])
            if "HYPRLAND_INSTANCE_SIGNATURE" in os.environ:
                subprocess.run(["hyprctl", "eval",
                                f'local c = dofile("{mode["files"]}/hypr.lua"); hl.config({{ general = {{ col = c }} }})'])
        switch_kde(settings, mode)

def follow(settings):
    watch = subprocess.Popen(["dconf", "watch", KEY], stdout=subprocess.PIPE, text=True)
    time.sleep(0.5)
    switch(settings)
    for line in watch.stdout:
        if line.startswith("/") and KEY.startswith(line.strip()):
            switch(settings)
    sys.exit("dconf watch ended")

if __name__ == "__main__":
    action = follow if sys.argv[2:] == ["--follow"] else switch
    action(json.loads(Path(sys.argv[1]).read_text()))

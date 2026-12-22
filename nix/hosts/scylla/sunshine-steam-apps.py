"""Write Sunshine's app list: the fixed apps plus one app per installed Steam game.

usage: sunshine-steam-apps <template.json> <apps.json> [--restart]

The template holds Sunshine's "env" and fixed "apps", and a "game" app whose
strings may contain @appid@. Box art comes from Steam's library cache,
converted to PNG next to the app list. With --restart, a changed list restarts
Sunshine so Moonlight sees it, but never while a session is streaming nor
within RESTART_SPACING of its last start; the restart then waits for a later
run.
"""

import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

TOOLS = re.compile(r"^(Proton\b|Steam Linux Runtime\b|Steamworks Common Redistributables$)")
ART = ["library_600x900.jpg", "library_capsule.jpg", "library_header.jpg", "header.jpg"]
FULLY_INSTALLED = 4
# systemd stops restarting sunshine.service after 5 starts in 500 s, manual
# restarts included; one install can change the list twice (game, then art).
RESTART_SPACING = 180


def log(message):
    print(f"sunshine-steam-apps: {message}", file=sys.stderr)


def parse_vdf(text):
    tokens = re.findall(r'"((?:[^"\\]|\\.)*)"|([{}])', text)
    root, stack, key = {}, [], None
    node = root
    for string, brace in tokens:
        if brace == "{":
            child = {}
            node[key] = child
            stack.append(node)
            node, key = child, None
        elif brace == "}":
            node = stack.pop()
        elif key is None:
            key = string
        else:
            node[key] = string
            key = None
    return root


def library_dirs(steam):
    folders = steam / "steamapps" / "libraryfolders.vdf"
    try:
        entries = parse_vdf(folders.read_text()).get("libraryfolders", {})
    except OSError as error:
        log(f"cannot read {folders}: {error}")
        return [steam / "steamapps"]
    dirs = [Path(entry["path"]) / "steamapps" for entry in entries.values() if isinstance(entry, dict) and "path" in entry]
    if not dirs:
        log(f"no libraries in {folders}; reading only {steam / 'steamapps'}")
        return [steam / "steamapps"]
    return dirs


def installed_games(steam):
    games = {}
    for library in library_dirs(steam):
        for manifest in sorted(library.glob("appmanifest_*.acf")):
            try:
                state = parse_vdf(manifest.read_text(errors="replace"))["AppState"]
                appid, name, flags = state["appid"], state["name"], int(state.get("StateFlags", "0"))
            except (OSError, KeyError, ValueError) as error:
                log(f"skipping {manifest}: {error!r}")
                continue
            if flags & FULLY_INSTALLED and not TOOLS.match(name):
                games[appid] = name
    return sorted(games.items(), key=lambda game: game[1].casefold())


def cover(steam, appid, covers):
    cache = steam / "appcache" / "librarycache" / appid
    for name in ART:
        sources = sorted(cache.rglob(name), key=lambda path: path.stat().st_mtime, reverse=True)
        if sources:
            break
    else:
        return None
    target = covers / f"steam-{appid}.png"
    if target.exists() and target.stat().st_mtime >= sources[0].stat().st_mtime:
        return target
    covers.mkdir(parents=True, exist_ok=True)
    partial = target.with_suffix(".tmp.png")
    result = subprocess.run(["magick", str(sources[0]), str(partial)], capture_output=True, text=True)
    if result.returncode != 0:
        log(f"cannot convert {sources[0]}: {result.stderr.strip()}")
        partial.unlink(missing_ok=True)
        return None
    partial.replace(target)
    return target


def substitute(value, appid):
    if isinstance(value, str):
        return value.replace("@appid@", appid)
    if isinstance(value, list):
        return [substitute(item, appid) for item in value]
    if isinstance(value, dict):
        return {key: substitute(item, appid) for key, item in value.items()}
    return value


def build(template, steam, covers):
    apps = list(template["apps"])
    taken = {app["name"] for app in apps}
    for appid, name in installed_games(steam):
        if name in taken:
            continue
        app = substitute(template["game"], appid)
        app["name"] = name
        art = cover(steam, appid, covers)
        if art:
            app["image-path"] = str(art)
        apps.append(app)
    return {"env": template.get("env", {}), "apps": apps}


def write_if_changed(path, content):
    if path.exists() and path.read_text() == content:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + ".tmp")
    partial.write_text(content)
    partial.replace(path)
    return True


def seconds_since_sunshine_started():
    result = subprocess.run(["systemctl", "--user", "show", "-P", "ActiveEnterTimestamp", "--timestamp=unix",
                             "sunshine.service"], capture_output=True, text=True)
    started = result.stdout.strip().lstrip("@")
    return time.time() - int(started) if started.isdigit() else float("inf")


def restart_when_idle(pending, changed, lock):
    if changed:
        pending.touch()
    if not pending.exists():
        return
    state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    marker = Path(os.environ.get("SUNSHINE_SESSION_MARKER", state / "sunshine-display/monitors.json"))
    if marker.exists():
        log("a session is streaming; Sunshine will pick up the new app list later")
        return
    if seconds_since_sunshine_started() < RESTART_SPACING:
        log("Sunshine started recently; it will pick up the new app list later")
        return
    # Sunshine's ExecStartPre runs this script too: it needs the lock, and it
    # removes the pending file itself.
    fcntl.flock(lock, fcntl.LOCK_UN)
    subprocess.run(["systemctl", "--user", "try-restart", "sunshine.service"], check=True)
    pending.unlink(missing_ok=True)
    log("restarted Sunshine to load the new app list")


def main(argv):
    if len(argv) not in (2, 3) or argv[2:] not in ([], ["--restart"]):
        sys.exit(__doc__)
    template = json.loads(Path(argv[0]).read_text())
    out = Path(argv[1])
    out.parent.mkdir(parents=True, exist_ok=True)
    lock = open(out.with_name(out.name + ".lock"), "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    steam = Path(os.environ.get("STEAM_ROOT", Path.home() / ".local/share/Steam"))
    apps = build(template, steam, out.parent / "covers")
    changed = write_if_changed(out, json.dumps(apps, indent=2) + "\n")
    pending = out.with_name(out.name + ".restart-pending")
    if argv[2:]:
        restart_when_idle(pending, changed, lock)
    else:
        pending.unlink(missing_ok=True)
    games = len(apps["apps"]) - len(template["apps"])
    log(f"{games} games, {'updated' if changed else 'unchanged'} {out}")


if __name__ == "__main__":
    main(sys.argv[1:])

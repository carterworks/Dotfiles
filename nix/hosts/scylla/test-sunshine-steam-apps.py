import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time
import unittest


SCRIPT = Path(__file__).with_name("sunshine-steam-apps.py")
TEMPLATE = {
    "env": {"PATH": "$(PATH)"},
    "apps": [{"name": "Desktop"}, {"name": "Steam Big Picture"}],
    "game": {"cmd": "sunshine-steam-game @appid@", "prep-cmd": [{"do": "start @appid@"}]},
}
FAKE_MAGICK = """#!/bin/sh
echo "$@" >> "$(dirname "$0")/magick.log"
cp "$1" "$2"
"""
FAKE_SYSTEMCTL = """#!/bin/sh
if [ "$2" = show ]; then
  echo "${FAKE_SUNSHINE_STARTED:-@1}"
  exit 0
fi
echo "$@" >> "$(dirname "$0")/systemctl.log"
if [ -n "$FAKE_START_PRE" ]; then
  exec timeout 5 sh -c "$FAKE_START_PRE"
fi
"""


def manifest(appid, name, flags=4):
    return f'"AppState"\n{{\n\t"appid"\t\t"{appid}"\n\t"name"\t\t"{name}"\n\t"StateFlags"\t\t"{flags}"\n}}\n'


class SunshineSteamApps(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name, body in [("magick", FAKE_MAGICK), ("systemctl", FAKE_SYSTEMCTL)]:
            (self.bin / name).write_text(body)
            (self.bin / name).chmod(0o755)
        self.steam = self.root / "Steam"
        self.games = self.root / "games"
        (self.steam / "steamapps").mkdir(parents=True)
        (self.games / "steamapps").mkdir(parents=True)
        (self.steam / "steamapps" / "libraryfolders.vdf").write_text(
            '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t\t"apps"\n\t\t{\n\t\t}\n\t}\n'
            '\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' % (self.steam, self.games))
        self.template = self.root / "template.json"
        self.template.write_text(json.dumps(TEMPLATE))
        self.out = self.root / "sunshine" / "apps.json"
        self.marker = self.root / "monitors.json"
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", STEAM_ROOT=str(self.steam),
                        SUNSHINE_SESSION_MARKER=str(self.marker))

    def install(self, library, appid, name, flags=4):
        (library / "steamapps" / f"appmanifest_{appid}.acf").write_text(manifest(appid, name, flags))

    def art(self, appid, relative):
        path = self.steam / "appcache" / "librarycache" / appid / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"art " + relative.encode())
        return path

    def run_script(self, *extra):
        result = subprocess.run([sys.executable, SCRIPT, self.template, self.out, *extra],
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(self.out.read_text())

    def log(self, name):
        path = self.bin / f"{name}.log"
        return path.read_text().splitlines() if path.exists() else []

    def test_lists_installed_games_from_every_library_after_the_fixed_apps(self):
        self.install(self.steam, "2379780", "Balatro")
        self.install(self.games, "813230", "ANIMAL WELL")
        apps = self.run_script()
        self.assertEqual([app["name"] for app in apps["apps"]],
                         ["Desktop", "Steam Big Picture", "ANIMAL WELL", "Balatro"])
        self.assertEqual(apps["env"], TEMPLATE["env"])

    def test_fills_the_game_template_with_the_appid(self):
        self.install(self.games, "2379780", "Balatro")
        game = self.run_script()["apps"][-1]
        self.assertEqual(game["cmd"], "sunshine-steam-game 2379780")
        self.assertEqual(game["prep-cmd"], [{"do": "start 2379780"}])

    def test_skips_steam_tools_and_unfinished_installs(self):
        for appid, name in [("1493710", "Proton Experimental"), ("1628350", "Steam Linux Runtime 3.0 (sniper)"),
                            ("228980", "Steamworks Common Redistributables")]:
            self.install(self.steam, appid, name)
        self.install(self.games, "1091500", "Cyberpunk 2077", flags=1026)
        self.install(self.games, "3527290", "PEAK", flags=6)
        names = [app["name"] for app in self.run_script()["apps"]]
        self.assertEqual(names, ["Desktop", "Steam Big Picture", "PEAK"])

    def test_a_fixed_app_keeps_its_name(self):
        self.install(self.games, "1", "Desktop")
        self.assertEqual(self.run_script()["apps"], TEMPLATE["apps"])

    def test_converts_portrait_art_once(self):
        self.install(self.games, "2379780", "Balatro")
        self.art("2379780", "abc/library_header.jpg")
        portrait = self.art("2379780", "def/library_600x900.jpg")
        cover = self.run_script()["apps"][-1]["image-path"]
        self.assertEqual(Path(cover), self.out.parent / "covers" / "steam-2379780.png")
        self.assertEqual(Path(cover).read_bytes(), portrait.read_bytes())
        self.run_script()
        self.assertEqual(len(self.log("magick")), 1)

    def test_a_game_without_art_has_no_cover(self):
        self.install(self.games, "2379780", "Balatro")
        self.assertNotIn("image-path", self.run_script()["apps"][-1])

    def test_an_unchanged_list_is_not_rewritten(self):
        self.install(self.games, "2379780", "Balatro")
        self.run_script()
        os.utime(self.out, (1, 1))
        self.run_script("--restart")
        self.assertEqual(self.out.stat().st_mtime, 1)
        self.assertEqual(self.log("systemctl"), [])

    def test_restarts_sunshine_when_the_list_changes(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), ["--user try-restart sunshine.service"])

    def test_sunshine_can_generate_its_list_while_it_restarts(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.env["FAKE_START_PRE"] = shlex.join(map(str, [sys.executable, SCRIPT, self.template, self.out]))
        self.run_script("--restart")
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), ["--user try-restart sunshine.service"])

    def test_a_failed_restart_is_retried(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.env["FAKE_START_PRE"] = "exit 1"
        failed = subprocess.run([sys.executable, SCRIPT, self.template, self.out, "--restart"],
                                env=self.env, capture_output=True, text=True)
        self.assertNotEqual(failed.returncode, 0)
        del self.env["FAKE_START_PRE"]
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), ["--user try-restart sunshine.service"] * 2)

    def test_waits_for_the_session_to_end_before_restarting(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.marker.write_text("[]")
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), [])
        self.marker.unlink()
        self.run_script("--restart")
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), ["--user try-restart sunshine.service"])

    def test_a_sunshine_start_clears_a_pending_restart(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.marker.write_text("[]")
        self.run_script("--restart")
        self.marker.unlink()
        self.run_script()
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), [])

    def test_waits_while_sunshine_started_recently(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        self.env["FAKE_SUNSHINE_STARTED"] = f"@{int(time.time()) - 60}"
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), [])
        self.env["FAKE_SUNSHINE_STARTED"] = f"@{int(time.time()) - 600}"
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), ["--user try-restart sunshine.service"])

    def test_an_unreadable_library_list_keeps_the_main_library(self):
        (self.steam / "steamapps" / "libraryfolders.vdf").write_text("")
        self.install(self.steam, "2379780", "Balatro")
        self.assertEqual(self.run_script()["apps"][-1]["name"], "Balatro")

    def test_finds_the_session_marker_without_the_environment(self):
        self.run_script()
        self.install(self.games, "2379780", "Balatro")
        del self.env["SUNSHINE_SESSION_MARKER"]
        self.env["XDG_STATE_HOME"] = str(self.root / "state")
        marker = self.root / "state" / "sunshine-display" / "monitors.json"
        marker.parent.mkdir(parents=True)
        marker.write_text("[]")
        self.run_script("--restart")
        self.assertEqual(self.log("systemctl"), [])


if __name__ == "__main__":
    unittest.main()

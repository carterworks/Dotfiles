import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

HERE = Path(__file__).parent


class SwitchTheme(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.calls = self.root / "calls"
        self.preference = self.root / "preference"
        self.changes = self.root / "changes"
        self.preference.write_text("'prefer-light'\n")
        os.mkfifo(self.changes)
        tools = self.root / "bin"
        tools.mkdir()
        for tool in ("dbus-send", "hyprctl", "pkill"):
            self.tool(tools / tool, f'echo "{tool} $*" >> {self.calls}')
        self.tool(tools / "dconf", f'[ "$1" = watch ] && exec cat {self.changes}; cat {self.preference}')
        modes = {}
        for mode, color in (("light", "229,233,240"), ("dark", "46,52,64")):
            files = self.root / f"files-{mode}"
            files.mkdir()
            (files / "kde.colors").write_text(f"[Colors:Window]\nBackgroundNormal={color}\n")
            modes[mode] = {"name": f"nord-{mode}", "files": str(files)}
        (self.root / "base").write_text("[KDE]\nAnimationDurationFactor=0.25\n")
        self.current = self.root / "state/current"
        self.kdeglobals = self.root / "kdeglobals"
        self.settings = self.root / "settings.json"
        self.settings.write_text(json.dumps({
            "current": str(self.current), "kdeglobals": str(self.kdeglobals),
            "kdeBase": str(self.root / "base"), "applyKde": str(HERE / "apply-kde-theme.py"), "modes": modes}))
        self.command = [sys.executable, str(HERE / "switch-desktop-theme.py"), str(self.settings)]
        self.env = os.environ | {"PATH": f"{tools}:{os.environ['PATH']}", "HYPRLAND_INSTANCE_SIGNATURE": "test"}

    def tool(self, path, body):
        path.write_text(f"#!{subprocess.check_output(['sh', '-c', 'command -v sh'], text=True).strip()}\n{body}\n")
        path.chmod(0o755)

    def assert_mode(self, mode):
        self.assertEqual(os.readlink(self.current), str(self.root / f"files-{mode}"))
        self.assertIn(f"ColorScheme = nord-{mode}", self.kdeglobals.read_text())

    def test_switches_both_ways_and_announces_only_changes(self):
        subprocess.run(self.command, env=self.env, check=True)
        self.assert_mode("light")
        announced = self.calls.read_text()
        self.assertIn("notifyChange", announced)
        self.assertIn("pkill -USR1", announced)
        self.assertIn(f"{self.root}/files-light/hypr.lua", announced)
        subprocess.run(self.command, env=self.env, check=True)
        self.assertEqual(self.calls.read_text(), announced)
        self.preference.write_text("'prefer-dark'\n")
        subprocess.run(self.command, env=self.env, check=True)
        self.assert_mode("dark")
        self.assertEqual(self.calls.read_text(), announced + announced.replace("files-light", "files-dark"))
        self.preference.write_text("'default'\n")
        subprocess.run(self.command, env=self.env, check=True)
        self.assert_mode("light")

    def test_a_kde_failure_does_not_swallow_any_announcement(self):
        self.kdeglobals.write_text("not a config file\n")
        self.assertNotEqual(subprocess.run(self.command, env=self.env, stderr=subprocess.DEVNULL).returncode, 0)
        self.assertIn("pkill -USR1", self.calls.read_text())
        self.kdeglobals.unlink()
        subprocess.run(self.command, env=self.env, check=True)
        self.assertIn("notifyChange", self.calls.read_text())

    def test_waits_for_another_run_before_reading_the_preference(self):
        self.current.parent.mkdir()
        with open(self.current.with_name("lock"), "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            process = subprocess.Popen(self.command, env=self.env)
            time.sleep(0.5)
            self.assertFalse(self.current.is_symlink())
            self.preference.write_text("'prefer-dark'\n")
        self.assertEqual(process.wait(timeout=10), 0)
        self.assert_mode("dark")

    def test_follows_changes_and_fails_when_the_watch_ends(self):
        process = subprocess.Popen([*self.command, "--follow"], env=self.env, stderr=subprocess.DEVNULL)
        self.addCleanup(process.kill)
        with self.changes.open("w") as changes:
            self.wait_for("light")
            self.preference.write_text("'prefer-dark'\n")
            changes.write("/org/gnome/desktop/interface/color-scheme\n  'prefer-dark'\n\n")
            changes.flush()
            self.wait_for("dark")
            self.preference.write_text("'prefer-light'\n")
            changes.write("/org/gnome/desktop/interface/\n\n")
            changes.flush()
            self.wait_for("light")
        self.assertNotEqual(process.wait(timeout=10), 0)

    def wait_for(self, mode):
        for _ in range(100):
            if self.current.is_symlink() and f"nord-{mode}" in (self.kdeglobals.read_text() if self.kdeglobals.exists() else ""):
                break
            time.sleep(0.1)
        self.assert_mode(mode)


if __name__ == "__main__":
    unittest.main()

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("sunshine-display.sh")
DP2 = {
    "id": 0, "name": "DP-2", "width": 3440, "height": 1440,
    "refreshRate": 99.982, "x": -3440, "y": 0, "scale": 1.25,
    "transform": 0, "disabled": False,
}
FALLBACK = {
    "id": 0, "name": "FALLBACK", "width": 1920, "height": 1080,
    "refreshRate": 60.0, "x": 0, "y": 0, "scale": 1,
    "transform": 0, "disabled": False,
}

# Behaves like Hyprland 0.57 as measured on scylla: rules merge into the
# existing output, `disabled` sticks until a rule sets it false, a disabled
# headless output cannot be removed, a rule for an absent output is stored and
# replies "ok", and FALLBACK exists only while no other output is enabled.
# FAKE_STUCK_MODE and FAKE_BROKEN_OUTPUT stand in for a compositor that
# refuses a request.
FAKE_HYPRCTL = '''
import json
import os
from pathlib import Path
import re
import sys

root = Path(os.environ["DISPLAY_TEST_ROOT"])
state_file = root / "hyprland.json"
state = json.loads(state_file.read_text())
args = sys.argv[1:]

def save():
    real = [m for m in state if m["name"] != "FALLBACK"]
    if not any(not m["disabled"] for m in real):
        real.append(dict(name="FALLBACK", width=1920, height=1080, refreshRate=60.0,
                         x=0, y=0, scale=1, transform=0, disabled=False))
    state_file.write_text(json.dumps(real))

if args[:3] == ["-j", "monitors", "all"]:
    print(json.dumps(state))
    sys.exit(0)

with (root / "applied").open("a") as log:
    log.write(" ".join(args) + "\\n")

if args[:3] == ["output", "create", "headless"]:
    state.append(dict(name=args[3], width=1920, height=1080, refreshRate=60.0,
                      x=0, y=0, scale=1, transform=0, disabled=False))
elif args[:2] == ["output", "remove"]:
    monitor = next((m for m in state if m["name"] == args[2] and not m["disabled"]), None)
    if monitor is None:
        print("output not found")
        sys.exit(0)
    state.remove(monitor)
elif args[0] == "eval":
    rule = args[1]
    name = re.search(r'output = "([^"]+)"', rule)[1]
    monitor = next((m for m in state if m["name"] == name), None)
    if monitor is None:
        print("ok")
        sys.exit(0)
    if name == os.environ.get("FAKE_BROKEN_OUTPUT"):
        print("error")
        sys.exit(0)
    disabled = re.search(r"disabled = (true|false)", rule)
    if disabled:
        monitor["disabled"] = disabled[1] == "true"
    mode = re.search(r'mode = "([0-9]+)x([0-9]+)@([0-9.]+)"', rule)
    if mode and not (name == "SUNSHINE" and os.environ.get("FAKE_STUCK_MODE")):
        monitor.update(width=int(mode[1]), height=int(mode[2]), refreshRate=float(mode[3]))
    position = re.search(r'position = "(-?[0-9]+)x(-?[0-9]+)"', rule)
    if position:
        monitor.update(x=int(position[1]), y=int(position[2]))
    scale = re.search(r"scale = ([0-9.]+)", rule)
    if scale:
        monitor["scale"] = float(scale[1])
else:
    sys.exit(f"unexpected hyprctl {args}")
save()
print("ok")
'''


class SunshineDisplay(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        XDG_STATE_HOME=str(self.root / "state"),
                        SUNSHINE_CLIENT_WIDTH="3840", SUNSHINE_CLIENT_HEIGHT="2160",
                        SUNSHINE_CLIENT_FPS="60", DISPLAY_TEST_ROOT=str(self.root))
        self.set_monitors([DP2])
        hyprctl = self.root / "hyprctl"
        hyprctl.write_text(f"#!{sys.executable}\n" + FAKE_HYPRCTL)
        hyprctl.chmod(0o755)

    def set_monitors(self, monitors):
        (self.root / "hyprland.json").write_text(json.dumps(monitors))

    def monitors(self):
        return {m["name"]: m for m in json.loads((self.root / "hyprland.json").read_text())}

    def enabled(self):
        return sorted(name for name, m in self.monitors().items() if not m["disabled"])

    def applied(self):
        path = self.root / "applied"
        return path.read_text().splitlines() if path.exists() else []

    def run_script(self, *args):
        return subprocess.run(["bash", str(SCRIPT), *args], env=self.env,
                              capture_output=True, text=True, timeout=30)

    def assert_ok(self, *args):
        result = self.run_script(*args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def test_start_streams_the_client_mode_on_the_only_enabled_output(self):
        self.assert_ok("start")
        self.assertEqual(self.enabled(), ["SUNSHINE"])
        sunshine = self.monitors()["SUNSHINE"]
        self.assertEqual((sunshine["width"], sunshine["height"], sunshine["refreshRate"]), (3840, 2160, 60))
        self.assertTrue(self.monitors()["DP-2"]["disabled"])

    def test_stop_restores_the_monitor_geometry_and_removes_the_output(self):
        self.assert_ok("start")
        self.assert_ok("stop")
        self.assertEqual(list(self.monitors()), ["DP-2"])
        self.assertEqual(self.monitors()["DP-2"], DP2)
        self.assertIn(
            'eval hl.monitor({ output = "DP-2", disabled = false, mode = "3440x1440@99.982", '
            'position = "-3440x0", scale = 1.25, transform = 0 })',
            self.applied())
        self.assertFalse((self.root / "state/sunshine-display/monitors.json").exists())

    def test_starting_twice_keeps_the_first_snapshot(self):
        self.assert_ok("start")
        self.env.update(SUNSHINE_CLIENT_WIDTH="2560", SUNSHINE_CLIENT_HEIGHT="1440", SUNSHINE_CLIENT_FPS="120")
        self.assert_ok("start")
        sunshine = self.monitors()["SUNSHINE"]
        self.assertEqual((sunshine["width"], sunshine["height"], sunshine["refreshRate"]), (2560, 1440, 120))
        self.assertEqual(self.applied().count("output create headless SUNSHINE"), 1)
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)

    def test_streams_with_the_monitor_off(self):
        self.set_monitors([FALLBACK])
        self.assert_ok("start")
        self.assertEqual(self.enabled(), ["SUNSHINE"])
        self.assert_ok("stop")
        self.assertEqual(list(self.monitors()), ["FALLBACK"])

    def test_stop_removes_a_disabled_stream_output(self):
        self.assert_ok("start")
        state = json.loads((self.root / "hyprland.json").read_text())
        next(m for m in state if m["name"] == "SUNSHINE")["disabled"] = True
        self.set_monitors(state)
        self.assert_ok("stop")
        self.assertEqual(list(self.monitors()), ["DP-2"])

    def test_failed_start_restores_the_monitors(self):
        self.env["FAKE_STUCK_MODE"] = "1"
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("restoring the monitors", result.stderr)
        self.assertEqual(list(self.monitors()), ["DP-2"])
        self.assertEqual(self.monitors()["DP-2"], DP2)
        self.assertFalse((self.root / "state/sunshine-display/monitors.json").exists())

    def test_a_disabled_monitor_stays_disabled(self):
        hdmi = dict(DP2, name="HDMI-A-1", x=0, disabled=True)
        self.set_monitors([DP2, hdmi])
        self.assert_ok("start")
        self.assert_ok("stop")
        self.assertEqual(self.monitors(), {"DP-2": DP2, "HDMI-A-1": hdmi})

    def test_stop_restores_around_an_unplugged_monitor(self):
        self.assert_ok("start")
        self.set_monitors([m for m in self.monitors().values() if m["name"] != "DP-2"])
        self.assert_ok("stop")
        self.assertEqual(list(self.monitors()), ["FALLBACK"])

    def test_failed_restore_after_failed_start_keeps_the_snapshot(self):
        self.env.update(FAKE_STUCK_MODE="1")
        hdmi = dict(DP2, name="HDMI-A-1", x=3440)
        self.set_monitors([DP2, hdmi])
        self.env["FAKE_BROKEN_OUTPUT"] = "HDMI-A-1"
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("kept", result.stderr)
        self.assertTrue((self.root / "state/sunshine-display/monitors.json").exists())

    def test_stop_restores_the_other_monitors_when_one_fails(self):
        hdmi = dict(DP2, name="HDMI-A-1", x=3440)
        self.set_monitors([DP2, hdmi])
        self.assert_ok("start")
        self.env["FAKE_BROKEN_OUTPUT"] = "DP-2"
        result = self.run_script("stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.monitors()["HDMI-A-1"]["disabled"])
        self.assertNotIn("SUNSHINE", self.monitors())
        self.assertTrue((self.root / "state/sunshine-display/monitors.json").exists())
        del self.env["FAKE_BROKEN_OUTPUT"]
        self.assert_ok("stop")
        self.assertEqual(self.monitors(), {"DP-2": DP2, "HDMI-A-1": hdmi})

    def test_start_with_a_damaged_snapshot_changes_nothing(self):
        snapshot = self.root / "state/sunshine-display/monitors.json"
        snapshot.parent.mkdir(parents=True)
        snapshot.write_text("")
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not a monitor snapshot", result.stderr)
        self.assertEqual(self.applied(), [])

    def test_stop_keeps_a_damaged_snapshot(self):
        self.assert_ok("start")
        snapshot = self.root / "state/sunshine-display/monitors.json"
        for damaged in ("", "{bad"):
            with self.subTest(snapshot=damaged):
                snapshot.write_text(damaged)
                result = self.run_script("stop")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("not a monitor snapshot", result.stderr)
                self.assertEqual(snapshot.read_text(), damaged)

    def test_whole_refresh_rates_keep_their_mode(self):
        self.set_monitors([dict(DP2, refreshRate=60.0)])
        self.assert_ok("start")
        self.assert_ok("stop")
        self.assertIn('mode = "3440x1440@60"', "\n".join(self.applied()))

    def test_stop_without_a_session_changes_nothing(self):
        self.assert_ok("stop")
        self.assertEqual(self.applied(), [])

    def test_start_without_the_client_mode_changes_nothing(self):
        del self.env["SUNSHINE_CLIENT_FPS"]
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SUNSHINE_CLIENT_FPS", result.stderr)
        self.assertEqual(self.applied(), [])

    def test_failed_restore_keeps_the_snapshot_for_a_retry(self):
        self.assert_ok("start")
        hyprctl = self.root / "hyprctl"
        working = hyprctl.read_text()
        hyprctl.write_text(f"#!{shutil.which('bash')}\n"
                           f'[ "$1" = -j ] && exec {sys.executable} "$0.py" "$@"; echo error; exit 0\n')
        (self.root / "hyprctl.py").write_text(working)
        result = self.run_script("stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((self.root / "state/sunshine-display/monitors.json").exists())
        hyprctl.write_text(working)
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)

    def test_hung_compositor_is_bounded(self):
        (self.root / "hyprctl").write_text(f"#!{shutil.which('bash')}\nsleep 30\n")
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()

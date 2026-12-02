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
    "transform": 0, "disabled": False, "mirrorOf": "none", "colorManagementPreset": "srgb",
}
TV = {
    "id": 1, "name": "HDMI-A-1", "width": 3840, "height": 2160,
    "refreshRate": 60.0, "x": 0, "y": 0, "scale": 1,
    "transform": 0, "disabled": True, "mirrorOf": "none", "colorManagementPreset": "srgb",
}

# Behaves like Hyprland 0.57 as measured on scylla: rules merge into the
# existing output, `disabled` sticks until a rule sets it false, any mode can
# be set on the forced connector, a rule for an absent output is stored and
# replies "ok", and FALLBACK exists only while no other output is enabled.
# FAKE_STUCK_MODE, FAKE_NO_HDR and FAKE_BROKEN_OUTPUT stand in for a compositor
# that refuses a request. FAKE_DEFERRED applies a rule only after the next
# monitor query, as Hyprland applies rules after replying "ok".
FAKE_HYPRCTL = '''
import json
import os
from pathlib import Path
import re
import subprocess
import sys

root = Path(os.environ["DISPLAY_TEST_ROOT"])
state_file = root / "hyprland.json"
state = json.loads(state_file.read_text())
args = sys.argv[1:]

def save():
    real = [m for m in state if m["name"] != "FALLBACK"]
    if not any(not m["disabled"] for m in real):
        real.append(dict(name="FALLBACK", width=1920, height=1080, refreshRate=60.0, x=0, y=0, scale=1,
                         transform=0, disabled=False, mirrorOf="none", colorManagementPreset="srgb"))
    state_file.write_text(json.dumps(real))

pending_file = root / "pending"

if args[:3] == ["-j", "monitors", "all"]:
    print(json.dumps(state))
    if pending_file.exists():
        rules = pending_file.read_text().splitlines()
        pending_file.unlink()
        for rule in rules:
            subprocess.run([sys.executable, __file__, "eval", rule], check=True,
                           env=dict(os.environ, FAKE_DEFERRED=""), stdout=subprocess.DEVNULL)
    sys.exit(0)

with (root / "applied").open("a") as log:
    log.write(" ".join(args) + "\\n")

if args[0] == "eval" and os.environ.get("FAKE_DEFERRED"):
    with pending_file.open("a") as pending:
        pending.write(args[1] + "\\n")
    print("ok")
    sys.exit(0)

if args[0] == "eval":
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
    if mode and not (name == "HDMI-A-1" and os.environ.get("FAKE_STUCK_MODE")):
        monitor.update(width=int(mode[1]), height=int(mode[2]), refreshRate=float(mode[3]))
    position = re.search(r'position = "(-?[0-9]+)x(-?[0-9]+)"', rule)
    if position:
        monitor.update(x=int(position[1]), y=int(position[2]))
    scale = re.search(r"scale = ([0-9.]+)", rule)
    if scale:
        monitor["scale"] = float(scale[1])
    mirror = re.search(r'mirror = "([^"]*)"', rule)
    if mirror:
        monitor["mirrorOf"] = mirror[1] or "none"
    cm = re.search(r'cm = "([a-z]+)"', rule)
    if cm and not (cm[1] == "hdr" and os.environ.get("FAKE_NO_HDR")):
        monitor["colorManagementPreset"] = cm[1]
else:
    sys.exit(f"unexpected hyprctl {args}")
save()
print("ok")
'''

SNAPSHOT = "state/sunshine-display/monitors.json"


class SunshineDisplay(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        XDG_STATE_HOME=str(self.root / "state"), SUNSHINE_DISPLAY_OUTPUT="HDMI-A-1",
                        SUNSHINE_CLIENT_WIDTH="3840", SUNSHINE_CLIENT_HEIGHT="2160",
                        SUNSHINE_CLIENT_FPS="60", SUNSHINE_CLIENT_HDR="false",
                        DISPLAY_TEST_ROOT=str(self.root))
        self.set_monitors([DP2, TV])
        hyprctl = self.root / "hyprctl"
        hyprctl.write_text(f"#!{sys.executable}\n" + FAKE_HYPRCTL)
        hyprctl.chmod(0o755)

    def set_monitors(self, monitors):
        (self.root / "hyprland.json").write_text(json.dumps(monitors))

    def monitors(self):
        return {m["name"]: m for m in json.loads((self.root / "hyprland.json").read_text())}

    def enabled(self):
        return sorted(name for name, m in self.monitors().items() if not m["disabled"])

    def tv(self):
        m = self.monitors()["HDMI-A-1"]
        return (m["width"], m["height"], m["refreshRate"], m["colorManagementPreset"], m["disabled"])

    def monitors_query(self):
        subprocess.run([str(self.root / "hyprctl"), "-j", "monitors", "all"], env=self.env,
                       check=True, stdout=subprocess.DEVNULL)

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
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv(), (3840, 2160, 60, "srgb", False))
        self.assertTrue(self.monitors()["DP-2"]["disabled"])

    def test_an_hdr_client_gets_an_hdr_output(self):
        self.env["SUNSHINE_CLIENT_HDR"] = "true"
        self.assert_ok("start")
        self.assertEqual(self.tv(), (3840, 2160, 60, "hdr", False))
        self.assertIn("bitdepth = 10", self.applied()[0])

    def test_start_takes_the_output_out_of_a_mirror(self):
        self.set_monitors([DP2, dict(TV, disabled=False, mirrorOf="0")])
        self.assert_ok("start")
        self.assertEqual(self.monitors()["HDMI-A-1"]["mirrorOf"], "none")

    def test_stop_restores_the_monitor_and_darkens_the_output(self):
        self.env["SUNSHINE_CLIENT_HDR"] = "true"
        self.assert_ok("start")
        self.assert_ok("stop")
        self.assertEqual(self.enabled(), ["DP-2"])
        self.assertEqual(self.monitors()["DP-2"], DP2)
        self.assertIn(
            'eval hl.monitor({ output = "DP-2", disabled = false, mode = "3440x1440@99.982", '
            'position = "-3440x0", scale = 1.25, transform = 0 })',
            self.applied())
        self.assertFalse((self.root / SNAPSHOT).exists())

    def test_starting_twice_keeps_the_first_snapshot(self):
        self.assert_ok("start")
        self.env.update(SUNSHINE_CLIENT_WIDTH="2560", SUNSHINE_CLIENT_HEIGHT="1440", SUNSHINE_CLIENT_FPS="120")
        self.assert_ok("start")
        self.assertEqual(self.tv()[:3], (2560, 1440, 120))
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)

    def test_streams_with_the_monitor_off_and_stays_lit_in_sdr(self):
        self.set_monitors([dict(DP2, disabled=True), TV])
        self.assert_ok("idle")
        self.assertEqual(self.tv(), (1920, 1080, 60, "srgb", False))
        self.env["SUNSHINE_CLIENT_HDR"] = "true"
        self.assert_ok("start")
        self.assertEqual(self.tv(), (3840, 2160, 60, "hdr", False))
        self.assert_ok("stop")
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv(), (1920, 1080, 60, "srgb", False))

    def test_idle_darkens_the_output_while_a_monitor_is_on(self):
        self.set_monitors([DP2, dict(TV, disabled=False)])
        self.assert_ok("idle")
        self.assertEqual(self.enabled(), ["DP-2"])

    def test_idle_lights_the_output_when_no_monitor_is_left(self):
        self.set_monitors([TV])
        self.assert_ok("idle")
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertNotIn("FALLBACK", self.monitors())

    def test_idle_changes_nothing_that_is_already_settled(self):
        self.assert_ok("idle")
        self.set_monitors([TV])
        self.assert_ok("idle")
        count = len(self.applied())
        self.assert_ok("idle")
        self.assertEqual(len(self.applied()), count)

    def test_idle_leaves_a_session_alone(self):
        self.assert_ok("start")
        count = len(self.applied())
        self.assert_ok("idle")
        self.assertEqual(len(self.applied()), count)
        self.assertEqual(self.enabled(), ["HDMI-A-1"])

    def test_a_missing_output_streams_the_active_monitor(self):
        self.set_monitors([DP2])
        result = self.assert_ok("start")
        self.assertIn("drm.edid_firmware", result.stderr)
        self.assertEqual(self.enabled(), ["DP-2"])
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)

    def test_an_output_that_refuses_hdr_streams_sdr(self):
        self.env.update(SUNSHINE_CLIENT_HDR="true", FAKE_NO_HDR="1")
        result = self.assert_ok("start")
        self.assertIn("did not take HDR", result.stderr)
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv()[3], "srgb")

    def test_a_monitor_switched_on_during_a_session_is_disabled_and_restored(self):
        self.assert_ok("start")
        state = self.monitors()
        state["DP-1"] = dict(DP2, name="DP-1", x=3440)
        self.set_monitors(list(state.values()))
        self.assert_ok("idle")
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assert_ok("stop")
        self.assertEqual(self.enabled(), ["DP-1", "DP-2"])

    def test_idle_restores_a_session_undone_by_a_config_reload(self):
        self.env["SUNSHINE_CLIENT_HDR"] = "true"
        self.assert_ok("start")
        state = self.monitors()
        state["DP-2"] = dict(DP2)
        state["HDMI-A-1"] = dict(state["HDMI-A-1"], disabled=True)
        self.set_monitors(list(state.values()))
        self.assert_ok("idle")
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv(), (3840, 2160, 60, "hdr", False))

    def test_stop_waits_for_the_restore_before_settling(self):
        self.assert_ok("start")
        self.env["FAKE_DEFERRED"] = "1"
        self.assert_ok("stop")
        del self.env["FAKE_DEFERRED"]
        self.monitors_query()
        self.assertEqual(self.enabled(), ["DP-2"])

    def test_failed_start_restores_the_monitors(self):
        self.env["FAKE_STUCK_MODE"] = "1"
        self.env["SUNSHINE_CLIENT_WIDTH"] = "2560"
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("restoring the monitors", result.stderr)
        self.assertEqual(self.enabled(), ["DP-2"])
        self.assertEqual(self.monitors()["DP-2"], DP2)
        self.assertFalse((self.root / SNAPSHOT).exists())

    def test_a_disabled_monitor_stays_disabled(self):
        other = dict(DP2, name="DP-1", x=0, disabled=True)
        self.set_monitors([DP2, other, TV])
        self.assert_ok("start")
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-1"], other)

    def test_stop_relights_the_output_around_an_unplugged_monitor(self):
        self.assert_ok("start")
        self.set_monitors([m for m in self.monitors().values() if m["name"] != "DP-2"])
        self.assert_ok("stop")
        self.assertEqual(self.enabled(), ["HDMI-A-1"])

    def test_failed_restore_after_failed_start_keeps_the_snapshot(self):
        self.env.update(FAKE_STUCK_MODE="1", SUNSHINE_CLIENT_WIDTH="2560")
        other = dict(DP2, name="DP-1", x=3440)
        self.set_monitors([DP2, other, TV])
        self.env["FAKE_BROKEN_OUTPUT"] = "DP-1"
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("kept", result.stderr)
        self.assertTrue((self.root / SNAPSHOT).exists())

    def test_stop_restores_the_other_monitors_when_one_fails(self):
        other = dict(DP2, name="DP-1", x=3440)
        self.set_monitors([DP2, other, TV])
        self.assert_ok("start")
        self.env["FAKE_BROKEN_OUTPUT"] = "DP-2"
        result = self.run_script("stop")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.monitors()["DP-1"]["disabled"])
        self.assertTrue((self.root / SNAPSHOT).exists())
        del self.env["FAKE_BROKEN_OUTPUT"]
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)
        self.assertEqual(self.monitors()["DP-1"], other)
        self.assertTrue(self.monitors()["HDMI-A-1"]["disabled"])

    def test_start_with_a_damaged_snapshot_changes_nothing(self):
        snapshot = self.root / SNAPSHOT
        snapshot.parent.mkdir(parents=True)
        snapshot.write_text("")
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not a monitor snapshot", result.stderr)
        self.assertEqual(self.applied(), [])

    def test_stop_keeps_a_damaged_snapshot(self):
        self.assert_ok("start")
        snapshot = self.root / SNAPSHOT
        for damaged in ("", "{bad"):
            with self.subTest(snapshot=damaged):
                snapshot.write_text(damaged)
                result = self.run_script("stop")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("not a monitor snapshot", result.stderr)
                self.assertEqual(snapshot.read_text(), damaged)

    def test_whole_refresh_rates_keep_their_mode(self):
        self.set_monitors([dict(DP2, refreshRate=60.0), TV])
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
        self.assertTrue((self.root / SNAPSHOT).exists())
        hyprctl.write_text(working)
        self.assert_ok("stop")
        self.assertEqual(self.monitors()["DP-2"], DP2)

    def test_hung_compositor_is_bounded(self):
        (self.root / "hyprctl").write_text(f"#!{shutil.which('bash')}\nsleep 30\n")
        result = self.run_script("start")
        self.assertNotEqual(result.returncode, 0)

    def test_watch_settles_on_every_monitor_change(self):
        script = self.root / "sunshine-display"
        script.write_text(f"#!{shutil.which('bash')}\n" + SCRIPT.read_text())
        script.chmod(0o755)
        (self.root / "socat").write_text(
            f"#!{shutil.which('bash')}\n"
            f"printf 'workspace>>1\\nmonitorremoved>>DP-2\\n'\n"
            f"python3 -c 'import json, os; p = os.environ[\"DISPLAY_TEST_ROOT\"] + \"/hyprland.json\"; "
            f"s = json.load(open(p)); [m.update(disabled=True) for m in s if m[\"name\"] == \"DP-2\"]; "
            f"json.dump(s, open(p, \"w\"))'\n"
            f"printf 'monitorremovedv2>>0,DP-2,x\\nconfigreloaded>>\\n'\n")
        (self.root / "socat").chmod(0o755)
        self.set_monitors([DP2, dict(TV, disabled=False)])
        self.env.update(XDG_RUNTIME_DIR=str(self.root), HYPRLAND_INSTANCE_SIGNATURE="sig")
        result = subprocess.run([str(script), "watch"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv(), (1920, 1080, 60, "srgb", False))

    def test_watch_restores_a_session_after_a_config_reload(self):
        self.env["SUNSHINE_CLIENT_HDR"] = "true"
        self.assert_ok("start")
        script = self.root / "sunshine-display"
        script.write_text(f"#!{shutil.which('bash')}\n" + SCRIPT.read_text())
        script.chmod(0o755)
        # A reload drops the runtime rules: the config disables HDMI-A-1 and
        # the catch-all rule brings DP-2 back. It comes after the watcher's
        # first idle, so only the event can restore the session.
        (self.root / "socat").write_text(
            f"#!{shutil.which('bash')}\n"
            f"sleep 2\n"
            f"python3 -c 'import json, os; p = os.environ[\"DISPLAY_TEST_ROOT\"] + \"/hyprland.json\"; "
            f"s = json.load(open(p)); [m.update(disabled=(m[\"name\"] != \"DP-2\")) for m in s]; "
            f"json.dump(s, open(p, \"w\"))'\n"
            f"printf 'configreloaded>>\\n'\n")
        (self.root / "socat").chmod(0o755)
        self.env.update(XDG_RUNTIME_DIR=str(self.root), HYPRLAND_INSTANCE_SIGNATURE="sig")
        result = subprocess.run([str(script), "watch"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.enabled(), ["HDMI-A-1"])
        self.assertEqual(self.tv(), (3840, 2160, 60, "hdr", False))


if __name__ == "__main__":
    unittest.main()

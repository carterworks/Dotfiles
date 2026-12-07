from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "tests"))
from hermetic import hermetic_env, run  # noqa: E402

REVISION = "0123456789abcdef0123456789abcdef01234567"
SSH = '''#!/bin/sh
printf '%s\\n' "$*" >> "$STATE/ssh.log"
for target; do
  if [ -f "$STATE/running-$target" ]; then
    cat "$STATE/running-$target"
    exit 0
  fi
done
echo "ssh: connect to host: Connection timed out" >&2
exit 255
'''
NIX = '''#!/bin/sh
printf '%s\\n' "$*" >> "$STATE/nix.log"
case "$*" in
  *metadata*) printf '{"revision":"%s"}\\n' "$REVISION" ;;
  *eval*)
    for arg; do
      case "$arg" in
        *'#nixosConfigurations.'*)
          host=${arg#*#nixosConfigurations.}
          host=${host%%.*}
          [ -f "$STATE/expected-$host" ] || { echo "error: eval failed" >&2; exit 1; }
          printf '%s' "$(cat "$STATE/expected-$host")"
          ;;
      esac
    done
    ;;
  *) exit 2 ;;
esac
'''
TOFU = '''#!/bin/sh
printf '%s\\n' "$*" >> "$STATE/tofu.log"
cat "$STATE/tofu-output"
exit "$(cat "$STATE/tofu-exit")"
'''
TOFU_RPI = '''#!/bin/sh
printf '%s\\n' "$*" >> "$STATE/tofu-rpi.log"
cat "$STATE/tofu-rpi-output"
exit "$(cat "$STATE/tofu-rpi-exit")"
'''


class DriftTests(unittest.TestCase):
    def run_drift(self, args=(), running=None, expected=None, env=None, truenas=(0, "No changes."), raspberrypi=(0, "No changes."), script=ROOT / "drift", setup=None):
        with tempfile.TemporaryDirectory() as state:
            state = Path(state)
            bin_dir = state / "bin"
            bin_dir.mkdir()
            if setup:
                script = setup(state, bin_dir)
            for name, body in (("ssh", SSH), ("nix", NIX), ("tofu", TOFU), ("tofu-rpi", TOFU_RPI)):
                (bin_dir / name).write_text(body)
                (bin_dir / name).chmod(0o755)
            for target, (path, activated, *failed) in (running or {}).items():
                (state / f"running-{target}").write_text(f"{path}\n{activated}\n{failed[0] if failed else 0}\n")
            for host, path in (expected or {}).items():
                (state / f"expected-{host}").write_text(path)
            (state / "tofu-exit").write_text(str(truenas[0]))
            (state / "tofu-output").write_text(truenas[1] + "\n")
            (state / "tofu-rpi-exit").write_text(str(raspberrypi[0]))
            (state / "tofu-rpi-output").write_text(raspberrypi[1] + "\n")
            script_env = {
                **hermetic_env(state, bin_dir),
                "STATE": str(state),
                "REVISION": REVISION,
                "TZ": "UTC",
                "TRUENAS_TOFU": str(bin_dir / "tofu"),
                "RASPBERRYPI_TOFU": str(bin_dir / "tofu-rpi"),
                **(env or {}),
            }
            script_env = {name: value for name, value in script_env.items() if value is not None}
            result = run(["bash", str(script), *args], script_env, bin_dir)
            result.nix = (state / "nix.log").read_text().splitlines()
            ssh_log = state / "ssh.log"
            result.ssh = ssh_log.read_text().splitlines() if ssh_log.exists() else []
            tofu_log = state / "tofu.log"
            result.tofu = tofu_log.read_text().splitlines() if tofu_log.exists() else []
            tofu_rpi_log = state / "tofu-rpi.log"
            result.tofu_rpi = tofu_rpi_log.read_text().splitlines() if tofu_rpi_log.exists() else []
            return result

    def line(self, result, host):
        return next(line for line in result.stdout.splitlines() if line.split()[:1] == [host])

    def test_reports_each_host_and_keeps_going_past_an_unreachable_one(self):
        result = self.run_drift(
            running={
                "scylla": ("/nix/store/aaa-scylla", 1794266337),
                "carter@prostagma": ("/nix/store/old-prostagma", 1794000000),
            },
            expected={
                "scylla": "/nix/store/aaa-scylla",
                "prostagma": "/nix/store/new-prostagma",
                "eltoro": "/nix/store/new-eltoro",
            },
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("in sync", self.line(result, "scylla"))
        self.assertIn("2026-11-09 23:18", self.line(result, "scylla"))
        self.assertIn("behind", self.line(result, "prostagma"))
        self.assertIn("2026-11-06 21:20", self.line(result, "prostagma"))
        self.assertIn("unreachable", self.line(result, "eltoro"))
        self.assertIn("not checked", self.line(result, "mac"))

    def test_all_in_sync_exits_zero(self):
        result = self.run_drift(
            running={
                "scylla": ("/nix/store/a", 1),
                "carter@prostagma": ("/nix/store/b", 1),
                "root@eltoro": ("/nix/store/c", 1),
            },
            expected={"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        for host in ("scylla", "prostagma", "eltoro"):
            self.assertIn("in sync", self.line(result, host))

    def test_failed_units_are_shown_and_fail_the_run(self):
        result = self.run_drift(
            running={
                "scylla": ("/nix/store/a", 1, 0),
                "carter@prostagma": ("/nix/store/b", 1, 2),
                "root@eltoro": ("/nix/store/old-c", 1, 1),
            },
            expected={"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertNotIn("FAILED", self.line(result, "scylla"))
        self.assertIn("in sync", self.line(result, "prostagma"))
        self.assertIn("FAILED UNITS: 2", self.line(result, "prostagma"))
        self.assertIn("behind", self.line(result, "eltoro"))
        self.assertIn("FAILED UNITS: 1", self.line(result, "eltoro"))

    def test_an_unreachable_host_shows_no_unit_count(self):
        result = self.run_drift(
            running={"scylla": ("/nix/store/a", 1, 0), "carter@prostagma": ("/nix/store/b", 1, 0)},
            expected={"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("unreachable", self.line(result, "eltoro"))
        self.assertNotIn("FAILED", self.line(result, "eltoro"))

    def test_compares_every_host_with_one_revision_of_the_ref(self):
        result = self.run_drift(["main"])
        self.assertIn("github:carterworks/dotfiles/main", result.nix[0])
        self.assertIn(REVISION[:12], result.stdout)
        evals = result.nix[1:]
        self.assertEqual(len(evals), 3)
        for host, call in zip(("scylla", "prostagma", "eltoro"), evals):
            self.assertIn(f"github:carterworks/dotfiles/{REVISION}#nixosConfigurations.{host}.", call)

    def test_defaults_to_release(self):
        result = self.run_drift()
        self.assertIn("github:carterworks/dotfiles/release", result.nix[0])

    def test_evaluation_failure_is_reported_per_host(self):
        result = self.run_drift(
            running={"scylla": ("/nix/store/a", 1), "root@eltoro": ("/nix/store/c", 1)},
            expected={"scylla": "/nix/store/a", "eltoro": "/nix/store/c"},
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("evaluation failed", self.line(result, "prostagma"))
        self.assertIn("in sync", self.line(result, "eltoro"))

    def test_ssh_targets_can_be_overridden(self):
        result = self.run_drift(
            expected={"scylla": "/a", "prostagma": "/b", "eltoro": "/c"},
            env={"PROSTAGMA_HOST": "admin@p", "ELTORO_HOST": "admin@e"},
        )
        self.assertEqual(len(result.ssh), 3)
        for target, call in zip(("scylla", "admin@p", "admin@e"), result.ssh):
            self.assertIn(f" {target} ", call)
            self.assertTrue(call.endswith(
                "readlink /run/current-system; stat -c %Y /run/current-system; systemctl --failed --no-legend | wc -l"
            ), call)

    def in_sync_hosts(self):
        return {
            "running": {
                "scylla": ("/nix/store/a", 1),
                "carter@prostagma": ("/nix/store/b", 1),
                "root@eltoro": ("/nix/store/c", 1),
            },
            "expected": {"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        }

    def test_truenas_matching_its_configuration_is_in_sync(self):
        result = self.run_drift(**self.in_sync_hosts())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("in sync", self.line(result, "truenas"))

    def test_truenas_drift_fails_the_run_and_shows_the_plan_summary(self):
        result = self.run_drift(
            **self.in_sync_hosts(),
            truenas=(2, "noise\nPlan: 0 to add, 1 to change, 0 to destroy.\nmore noise"),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("drifted", self.line(result, "truenas"))
        self.assertEqual(self.line(result, "truenas").split(None, 2)[2], "0 to add, 1 to change, 0 to destroy.")
        self.assertIn("in sync", self.line(result, "raspberrypi"))
        self.assertNotIn("noise", result.stdout)

    def test_truenas_plan_failure_is_reported(self):
        result = self.run_drift(**self.in_sync_hosts(), truenas=(1, "Error: connection refused"))
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("plan failed", self.line(result, "truenas"))

    def test_raspberrypi_matching_its_configuration_is_in_sync(self):
        result = self.run_drift(**self.in_sync_hosts())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("in sync", self.line(result, "raspberrypi"))

    def test_raspberrypi_drift_fails_the_run_and_shows_the_plan_summary(self):
        result = self.run_drift(
            **self.in_sync_hosts(),
            raspberrypi=(2, "noise\nPlan: 1 to add, 0 to change, 0 to destroy.\nmore noise"),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("drifted", self.line(result, "raspberrypi"))
        self.assertEqual(self.line(result, "raspberrypi").split(None, 2)[2], "1 to add, 0 to change, 0 to destroy.")
        self.assertNotIn("noise", result.stdout)

    def test_raspberrypi_plan_failure_is_reported(self):
        result = self.run_drift(**self.in_sync_hosts(), raspberrypi=(1, "Error: connection refused"))
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("plan failed", self.line(result, "raspberrypi"))
        self.assertIn("run infra/raspberrypi/tofu plan", self.line(result, "raspberrypi"))

    def test_tofu_hosts_are_only_planned_never_applied(self):
        result = self.run_drift(**self.in_sync_hosts())
        self.assertEqual(len(result.tofu), 1)
        self.assertEqual(len(result.tofu_rpi), 1)
        for call in (result.tofu[0], result.tofu_rpi[0]):
            args = call.split()
            self.assertEqual(args[0], "plan")
            self.assertIn("-detailed-exitcode", args)
            self.assertIn("-input=false", args)
            self.assertNotIn("apply", args)

    def test_truenas_is_planned_from_the_main_checkout_when_run_from_a_worktree(self):
        def setup(state, bin_dir):
            main, worktree = make_checkout_with_worktree(state, bin_dir)
            (main / "infra/truenas/tofu").unlink()
            (main / "infra/truenas/tofu").symlink_to(bin_dir / "tofu")
            return worktree / "drift"

        result = self.run_drift(**self.in_sync_hosts(), env={"TRUENAS_TOFU": None}, setup=setup)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("in sync", self.line(result, "truenas"))
        self.assertEqual(len(result.tofu), 1)

    def test_raspberrypi_is_planned_from_the_main_checkout_when_run_from_a_worktree(self):
        def setup(state, bin_dir):
            main, worktree = make_checkout_with_worktree(state, bin_dir)
            (main / "infra/raspberrypi/tofu").unlink()
            (main / "infra/raspberrypi/tofu").symlink_to(bin_dir / "tofu-rpi")
            return worktree / "drift"

        result = self.run_drift(**self.in_sync_hosts(), env={"RASPBERRYPI_TOFU": None}, setup=setup)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("in sync", self.line(result, "raspberrypi"))
        self.assertEqual(len(result.tofu_rpi), 1)


class TofuWrapperTests(unittest.TestCase):
    def test_refuses_to_run_in_a_worktree(self):
        with tempfile.TemporaryDirectory() as home:
            home = Path(home)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            main, worktree = make_checkout_with_worktree(home, bin_dir)
            env = hermetic_env(home, bin_dir)
            result = run(["bash", str(worktree / "infra/truenas/tofu"), "plan"], env, bin_dir)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"refusing to run in a worktree: the state is in {main}/infra/truenas", result.stderr)
        self.assertNotIn("unexpected call", result.stderr)

    def test_runs_in_the_main_checkout_even_with_a_worktrees_git_dir_exported(self):
        with tempfile.TemporaryDirectory() as home:
            home = Path(home)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            main, worktree = make_checkout_with_worktree(home, bin_dir)
            env = {**hermetic_env(home, bin_dir), "GIT_DIR": str(main / ".git/worktrees/worktree")}
            result = run(["bash", str(main / "infra/truenas/tofu"), "plan"], env, bin_dir)
        self.assertNotIn("refusing", result.stderr)
        self.assertIn("cannot read TRUENAS_TOFU_STATE_PASSPHRASE from fnox", result.stderr)

    def test_raspberrypi_refuses_to_run_in_a_worktree(self):
        with tempfile.TemporaryDirectory() as home:
            home = Path(home)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            main, worktree = make_checkout_with_worktree(home, bin_dir)
            env = hermetic_env(home, bin_dir)
            result = run(["bash", str(worktree / "infra/raspberrypi/tofu"), "plan"], env, bin_dir)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"refusing to run in a worktree: the state is in {main}/infra/raspberrypi", result.stderr)
        self.assertNotIn("unexpected call", result.stderr)

    def test_raspberrypi_runs_in_the_main_checkout_even_with_a_worktrees_git_dir_exported(self):
        with tempfile.TemporaryDirectory() as home:
            home = Path(home)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            main, worktree = make_checkout_with_worktree(home, bin_dir)
            env = {**hermetic_env(home, bin_dir), "GIT_DIR": str(main / ".git/worktrees/worktree")}
            result = run(["bash", str(main / "infra/raspberrypi/tofu"), "plan"], env, bin_dir)
        self.assertNotIn("refusing", result.stderr)
        self.assertIn("cannot read RASPBERRYPI_TOFU_STATE_PASSPHRASE from fnox", result.stderr)


def make_checkout_with_worktree(home, bin_dir):
    (bin_dir / "git").symlink_to(shutil.which("git"))
    main = home / "checkout"
    (main / "infra/truenas").mkdir(parents=True)
    (main / "infra/raspberrypi").mkdir(parents=True)
    shutil.copy(ROOT / "drift", main / "drift")
    shutil.copy(ROOT / "infra/truenas/tofu", main / "infra/truenas/tofu")
    shutil.copy(ROOT / "infra/raspberrypi/tofu", main / "infra/raspberrypi/tofu")
    git = ["git", "-c", "user.name=test", "-c", "user.email=test@example.invalid", "-c", "init.defaultBranch=main"]
    git_env = {"HOME": str(home), "PATH": str(bin_dir), "GIT_CONFIG_NOSYSTEM": "1"}
    for command in (["init", "-q"], ["add", "."], ["commit", "-qm", "init"], ["worktree", "add", "-q", "--detach", str(home / "worktree")]):
        subprocess.run([*git, "-C", str(main), *command], env=git_env, check=True)
    return main.resolve(), (home / "worktree").resolve()


if __name__ == "__main__":
    unittest.main()

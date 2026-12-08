from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest


ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "tests"))
from hermetic import hermetic_env, run  # noqa: E402

REVISION = "0123456789abcdef0123456789abcdef01234567"
OLD_REVISION = "fedcba9876543210fedcba9876543210fedcba98"

SSH = '''#!/bin/sh
printf '%s\\n' "$*" >> "$STATE/ssh.log"
for target; do
  if [ -f "$STATE/running-$target" ]; then
    case "$*" in
      *fastfetch*)
        printf 'FAKE-FASTFETCH %s\\n' "$target"
        exit 0
        ;;
    esac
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
        *'#darwinConfigurations.'*)
          [ -f "$STATE/expected-mac" ] || { echo "error: eval failed" >&2; exit 1; }
          printf '%s' "$(cat "$STATE/expected-mac")"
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

FASTFETCH = '''#!/bin/sh
printf 'FAKE-FASTFETCH local %s\\n' "$*"
'''


def probe_payload(
    system_path="/nix/store/aaa-host",
    mtime=1794266337,
    generation=42,
    rev=REVISION,
    dirty=False,
    branch=None,
    reboot_needed=False,
    failed_units=(),
    auto_upgrade=None,
    next_upgrade=None,
):
    meta = {}
    if rev is not None:
        meta["rev"] = rev
    if dirty:
        meta["dirty"] = True
    if branch:
        meta["branch"] = branch
    kernel_boot = "/nix/store/k1-kernel"
    initrd_boot = "/nix/store/i1-initrd"
    kernel_cur = "/nix/store/k2-kernel" if reboot_needed else kernel_boot
    initrd_cur = "/nix/store/i2-initrd" if reboot_needed else initrd_boot
    upg = ""
    if auto_upgrade:
        upg = f"{auto_upgrade[0]}\n{auto_upgrade[1]}\n{next_upgrade or ''}"
    parts = [
        system_path,
        str(mtime),
        f"system-{generation}-link",
        json.dumps(meta) if meta else "",
        "\n".join([kernel_boot, initrd_boot, kernel_cur, initrd_cur]),
        "\n".join(failed_units),
        upg,
    ]
    return "\n---SPLIT---\n".join(parts) + "\n"


class FakeGitHubServer:
    def __init__(self, responses):
        self.responses = responses
        self.requests = []
        server_ref = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                server_ref.requests.append(self.path)
                payload = server_ref.responses.get(self.path)
                if payload is None:
                    self.send_response(404)
                    self.end_headers()
                    self.wfile.write(b'{"message":"Not Found"}')
                    return
                code, body = payload
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(body).encode("utf-8"))

            def log_message(self, format, *args):
                pass

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.httpd.server_address[1]
        self.thread = threading.Thread(target=self.httpd.serve_forever, kwargs={"poll_interval": 0.05}, daemon=True)

    @property
    def url(self):
        return f"http://127.0.0.1:{self.port}"

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, exc_type, exc, tb):
        self.httpd.shutdown()
        self.httpd.server_close()


class StatusTests(unittest.TestCase):
    def run_status(
        self,
        args=(),
        *,
        running=None,
        expected=None,
        github_responses=None,
        local_meta=None,
        local_host="workstation",
        env=None,
        truenas=(0, "No changes."),
        raspberrypi=(0, "No changes."),
        script=ROOT / "status",
        setup=None,
    ):
        with tempfile.TemporaryDirectory() as state, FakeGitHubServer(github_responses or {}) as gh:
            state = Path(state)
            bin_dir = state / "bin"
            bin_dir.mkdir()
            if setup:
                script = setup(state, bin_dir)
            for name, body in (
                ("ssh", SSH),
                ("nix", NIX),
                ("tofu", TOFU),
                ("tofu-rpi", TOFU_RPI),
                ("fastfetch", FASTFETCH),
            ):
                (bin_dir / name).write_text(body)
                (bin_dir / name).chmod(0o755)
            for target, payload in (running or {}).items():
                (state / f"running-{target}").write_text(payload)
            for host, path in (expected or {}).items():
                (state / f"expected-{host}").write_text(path)
            (state / "tofu-exit").write_text(str(truenas[0]))
            (state / "tofu-output").write_text(truenas[1] + "\n")
            (state / "tofu-rpi-exit").write_text(str(raspberrypi[0]))
            (state / "tofu-rpi-output").write_text(raspberrypi[1] + "\n")

            current_system = state / "current-system"
            target_store = state / "fake-store-system"
            target_store.mkdir()
            current_system.symlink_to(target_store)
            os.utime(current_system, (1794266337, 1794266337), follow_symlinks=False)

            profile_system = state / "profile-system"
            profile_system.symlink_to("system-116-link")

            meta_file = state / "dotfiles-status.json"
            if local_meta is not None:
                meta_file.write_text(json.dumps(local_meta))

            script_env = {
                **hermetic_env(state, bin_dir),
                "STATE": str(state),
                "REVISION": REVISION,
                "TZ": "UTC",
                "DOTFILES_GITHUB_API": gh.url,
                "DOTFILES_STATUS_HOST": local_host,
                "DOTFILES_CURRENT_SYSTEM": str(current_system),
                "DOTFILES_SYSTEM_PROFILE": str(profile_system),
                "DOTFILES_STATUS_METADATA": str(meta_file),
                "TRUENAS_TOFU": str(bin_dir / "tofu"),
                "RASPBERRYPI_TOFU": str(bin_dir / "tofu-rpi"),
                **(env or {}),
            }
            script_env = {name: value for name, value in script_env.items() if value is not None}
            result = run([sys.executable, str(script), *args], script_env, bin_dir)
            nix_log = state / "nix.log"
            result.nix = nix_log.read_text().splitlines() if nix_log.exists() else []
            ssh_log = state / "ssh.log"
            result.ssh = ssh_log.read_text().splitlines() if ssh_log.exists() else []
            tofu_log = state / "tofu.log"
            result.tofu = tofu_log.read_text().splitlines() if tofu_log.exists() else []
            tofu_rpi_log = state / "tofu-rpi.log"
            result.tofu_rpi = tofu_rpi_log.read_text().splitlines() if tofu_rpi_log.exists() else []
            result.github_requests = list(gh.requests)
            return result

    def line(self, result, host):
        return next(line for line in result.stdout.splitlines() if line.split()[:1] == [host])

    def test_local_in_sync_formats(self):
        gh = {
            f"/repos/carterworks/dotfiles/compare/{REVISION}...main": (
                200,
                {"status": "identical", "ahead_by": 0, "behind_by": 0, "commits": []},
            )
        }
        meta = {"host": "mac", "branch": "main", "rev": REVISION, "dirty": False}

        pretty = self.run_status(local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(pretty.returncode, 0, pretty.stderr)
        self.assertIn("in sync", pretty.stdout)
        self.assertIn("2026-11-09 23:18 UTC", pretty.stdout)
        self.assertIn("#116", pretty.stdout)

        oneline = self.run_status(["--oneline"], local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(oneline.returncode, 0, oneline.stderr)
        self.assertEqual(len(oneline.stdout.strip().splitlines()), 1)
        self.assertIn("mac", oneline.stdout)
        self.assertIn("in sync", oneline.stdout)

        field = self.run_status(["--field", "pending"], local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(field.returncode, 0, field.stderr)
        self.assertEqual(field.stdout.strip(), "0")

        as_json = self.run_status(["--json"], local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(as_json.returncode, 0, as_json.stderr)
        data = json.loads(as_json.stdout)
        self.assertEqual(data["host"], "mac")
        self.assertEqual(data["state"], "in sync")
        self.assertEqual(data["pending"], 0)
        self.assertEqual(data["generation"], 116)

    def test_local_behind_reports_pending_commits_and_exits_one(self):
        gh = {
            f"/repos/carterworks/dotfiles/compare/{OLD_REVISION}...main": (
                200,
                {
                    "status": "ahead",
                    "ahead_by": 2,
                    "behind_by": 0,
                    "commits": [
                        {"commit": {"message": "first change\n\nbody"}},
                        {"commit": {"message": "second change"}},
                    ],
                },
            )
        }
        meta = {"host": "mac", "branch": "main", "rev": OLD_REVISION, "dirty": False}
        result = self.run_status(local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("behind (2 updates)", result.stdout)
        self.assertIn("first change", result.stdout)
        self.assertIn("second change", result.stdout)

    def test_offline_skips_github_and_exits_zero(self):
        meta = {"host": "mac", "branch": "main", "rev": OLD_REVISION, "dirty": False}
        result = self.run_status(["--offline", "--oneline"], local_host="mac", local_meta=meta)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.github_requests, [])
        self.assertIn("offline", result.stdout)

    def test_complete_runs_fastfetch_and_status(self):
        gh = {
            f"/repos/carterworks/dotfiles/compare/{REVISION}...main": (
                200,
                {"status": "identical", "ahead_by": 0, "behind_by": 0, "commits": []},
            )
        }
        meta = {"host": "mac", "branch": "main", "rev": REVISION, "dirty": False}
        result = self.run_status(["--complete"], local_host="mac", local_meta=meta, github_responses=gh)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("FAKE-FASTFETCH local", result.stdout)
        self.assertIn("in sync", result.stdout)

    def test_single_remote_host_uses_release_branch_and_complete(self):
        gh = {
            f"/repos/carterworks/dotfiles/compare/{REVISION}...release": (
                200,
                {"status": "identical", "ahead_by": 0, "behind_by": 0, "commits": []},
            )
        }
        result = self.run_status(
            ["prostagma", "--complete"],
            running={
                "carter@prostagma": probe_payload(
                    rev=REVISION,
                    branch="release",
                    reboot_needed=True,
                    auto_upgrade=("success", "Tue 2026-11-10 04:42:00 MST"),
                    next_upgrade="Wed 2026-11-11 04:30:00 MST",
                )
            },
            github_responses=gh,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("FAKE-FASTFETCH carter@prostagma", result.stdout)
        self.assertIn("carterworks/dotfiles@release", result.stdout)
        self.assertIn("required (kernel/initrd changed)", result.stdout)
        self.assertIn("success (Tue 2026-11-10 04:42:00 MST)", result.stdout)

    def test_workstation_tracks_main_and_servers_track_release_in_fleet(self):
        gh = {
            f"/repos/carterworks/dotfiles/compare/{REVISION}...main": (
                200,
                {"status": "identical", "ahead_by": 0, "behind_by": 0, "commits": []},
            ),
            f"/repos/carterworks/dotfiles/compare/{REVISION}...release": (
                200,
                {"status": "identical", "ahead_by": 0, "behind_by": 0, "commits": []},
            ),
        }
        result = self.run_status(
            ["fleet"],
            running={
                "scylla": probe_payload(rev=REVISION, branch="main"),
                "carter@prostagma": probe_payload(rev=REVISION, branch="release"),
                "root@eltoro": probe_payload(rev=REVISION, branch="release"),
            },
            github_responses=gh,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"/repos/carterworks/dotfiles/compare/{REVISION}...main", result.github_requests)
        self.assertIn(f"/repos/carterworks/dotfiles/compare/{REVISION}...release", result.github_requests)
        for host in ("scylla", "prostagma", "eltoro", "truenas", "raspberrypi"):
            self.assertIn("in sync", self.line(result, host))
        self.assertIn("not checked", self.line(result, "mac"))

    def test_fleet_exact_matches_drift_semantics(self):
        result = self.run_status(
            ["fleet", "--exact", "--ref", "release"],
            running={
                "scylla": probe_payload(system_path="/nix/store/aaa-scylla", mtime=1794266337),
                "carter@prostagma": probe_payload(system_path="/nix/store/old-prostagma", mtime=1794000000),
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
        self.assertIn("github:carterworks/dotfiles/release", result.nix[0])

    def test_failed_units_are_shown_and_fail_the_run(self):
        result = self.run_status(
            ["fleet", "--exact", "--ref", "release"],
            running={
                "scylla": probe_payload(system_path="/nix/store/a"),
                "carter@prostagma": probe_payload(system_path="/nix/store/b", failed_units=("caddy.service", "immich.service")),
                "root@eltoro": probe_payload(system_path="/nix/store/old-c", failed_units=("hermes.service",)),
            },
            expected={"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertNotIn("FAILED", self.line(result, "scylla"))
        self.assertIn("FAILED UNITS: 2", self.line(result, "prostagma"))
        self.assertIn("behind", self.line(result, "eltoro"))
        self.assertIn("FAILED UNITS: 1", self.line(result, "eltoro"))

    def test_ssh_targets_can_be_overridden(self):
        result = self.run_status(
            ["fleet", "--exact", "--ref", "release"],
            running={
                "scylla": probe_payload(system_path="/a"),
                "admin@p": probe_payload(system_path="/b"),
                "admin@e": probe_payload(system_path="/c"),
            },
            expected={"scylla": "/a", "prostagma": "/b", "eltoro": "/c"},
            env={"PROSTAGMA_HOST": "admin@p", "ELTORO_HOST": "admin@e"},
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        joined = "\n".join(result.ssh)
        for target in ("scylla", "admin@p", "admin@e"):
            self.assertIn(f" {target} ", joined)

    def in_sync_exact_args(self):
        return {
            "args": ["fleet", "--exact", "--ref", "release"],
            "running": {
                "scylla": probe_payload(system_path="/nix/store/a"),
                "carter@prostagma": probe_payload(system_path="/nix/store/b"),
                "root@eltoro": probe_payload(system_path="/nix/store/c"),
            },
            "expected": {"scylla": "/nix/store/a", "prostagma": "/nix/store/b", "eltoro": "/nix/store/c"},
        }

    def test_truenas_drift_fails_and_shows_plan_summary(self):
        result = self.run_status(
            **self.in_sync_exact_args(),
            truenas=(2, "noise\nPlan: 0 to add, 1 to change, 0 to destroy.\nmore noise"),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("drifted", self.line(result, "truenas"))
        self.assertIn("0 to add, 1 to change, 0 to destroy.", self.line(result, "truenas"))
        self.assertIn("in sync", self.line(result, "raspberrypi"))
        self.assertNotIn("noise", result.stdout)

    def test_raspberrypi_plan_failure_is_reported(self):
        result = self.run_status(
            **self.in_sync_exact_args(),
            raspberrypi=(1, "Error: connection refused"),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("plan failed", self.line(result, "raspberrypi"))
        self.assertIn("run infra/raspberrypi/tofu plan", self.line(result, "raspberrypi"))

    def test_tofu_hosts_are_only_planned_never_applied(self):
        result = self.run_status(**self.in_sync_exact_args())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(result.tofu), 1)
        self.assertEqual(len(result.tofu_rpi), 1)
        for call in (result.tofu[0], result.tofu_rpi[0]):
            args = call.split()
            self.assertEqual(args[0], "plan")
            self.assertIn("-detailed-exitcode", args)
            self.assertIn("-input=false", args)
            self.assertNotIn("apply", args)

    def test_tofu_hosts_planned_from_main_checkout_when_run_from_worktree(self):
        def setup(state, bin_dir):
            main, worktree = make_checkout_with_worktree(state, bin_dir)
            (main / "infra/truenas/tofu").unlink()
            (main / "infra/truenas/tofu").symlink_to(bin_dir / "tofu")
            (main / "infra/raspberrypi/tofu").unlink()
            (main / "infra/raspberrypi/tofu").symlink_to(bin_dir / "tofu-rpi")
            return worktree / "status"

        result = self.run_status(
            **self.in_sync_exact_args(),
            env={"TRUENAS_TOFU": None, "RASPBERRYPI_TOFU": None},
            setup=setup,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("in sync", self.line(result, "truenas"))
        self.assertIn("in sync", self.line(result, "raspberrypi"))
        self.assertEqual(len(result.tofu), 1)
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
    shutil.copy(ROOT / "status", main / "status")
    shutil.copy(ROOT / "infra/truenas/tofu", main / "infra/truenas/tofu")
    shutil.copy(ROOT / "infra/raspberrypi/tofu", main / "infra/raspberrypi/tofu")
    git = ["git", "-c", "user.name=test", "-c", "user.email=test@example.invalid", "-c", "init.defaultBranch=main"]
    git_env = {"HOME": str(home), "PATH": str(bin_dir), "GIT_CONFIG_NOSYSTEM": "1"}
    for command in (["init", "-q"], ["add", "."], ["commit", "-qm", "init"], ["worktree", "add", "-q", "--detach", str(home / "worktree")]):
        subprocess.run([*git, "-C", str(main), *command], env=git_env, check=True)
    return main.resolve(), (home / "worktree").resolve()


if __name__ == "__main__":
    unittest.main()

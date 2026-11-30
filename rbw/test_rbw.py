import os
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest


HERE = Path(__file__).parent
PINENTRY = HERE / "rbw-pinentry"
UNLOCK = HERE / "rbw-unlock-file"
CANCELLED = "ERR 83886179"

# What rbw-agent writes to its pinentry (src/pinentry.rs): the first unlock
# attempt, a retry after a wrong password, and a login's two-step prompt.
REQUEST = "SETTITLE rbw\nSETPROMPT Master Password\nSETDESC Unlock the local database for 'rbw'\nGETPIN\n"
RETRY = ("SETTITLE rbw\nSETPROMPT Master Password\nSETDESC Unlock the local database for 'rbw'\n"
         "SETERROR invalid password (attempt 2/3)\nGETPIN\n")
TWO_STEP = "SETTITLE rbw\nSETPROMPT Authenticator App\nSETDESC Enter the 6 digit verification code\nGETPIN\n"


def decode(line):
    out, i = bytearray(), 0
    raw = line.encode()
    while i < len(raw):
        if raw[i:i + 1] == b"%" and i + 2 < len(raw):
            out.append(int(raw[i + 1:i + 3], 16))
            i += 3
        else:
            out.append(raw[i])
            i += 1
    return out.decode()


def pins(output):
    return [decode(line[2:]) for line in output.splitlines() if line.startswith("D ")]


class Base(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.runtime = self.root / "run"
        self.runtime.mkdir(mode=0o700)
        self.fallback_log = self.root / "fallback.log"
        self.env = {
            "PATH": os.environ["PATH"],
            "XDG_RUNTIME_DIR": str(self.runtime),
        }
        for kind in ("terminal", "graphical"):
            stub = self.root / f"{kind}-pinentry"
            stub.write_text(f'#!/bin/sh\necho "{kind} $@" > {self.fallback_log}\necho "OK {kind}"\n')
            stub.chmod(0o755)
            self.env[f"RBW_PINENTRY_{kind.upper()}"] = str(stub)


class Pinentry(Base):
    def setUp(self):
        super().setUp()
        self.handoff = self.root / "handoff"

    def pinentry(self, request=REQUEST, args=("--timeout", "0"), user_data=None):
        env = dict(self.env)
        if user_data is not None:
            env["PINENTRY_USER_DATA"] = user_data
        return subprocess.run(["bash", str(PINENTRY), *args], input=request, env=env,
                              capture_output=True, text=True, timeout=10)

    def offer(self, password):
        self.handoff.mkdir(mode=0o700)
        (self.handoff / "password").write_text(password)
        return f"rbw-unlock-file:{self.handoff}"

    def test_answers_every_command_then_returns_the_handed_off_password(self):
        result = self.pinentry(user_data=self.offer("pa%ss word\n"))
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertTrue(lines[0].startswith("OK"))
        self.assertEqual(lines[1:4], ["OK"] * 3)
        self.assertTrue(lines[4].startswith("D "))
        self.assertEqual(decode(lines[4][2:]), "pa%ss word")
        self.assertEqual(lines[5], "OK")

    def test_escapes_line_breaks_inside_the_password(self):
        result = self.pinentry(user_data=self.offer("a\rb\nc%d"))
        self.assertEqual(pins(result.stdout), ["a\rb\nc%d"])
        self.assertNotIn("\r", result.stdout)

    def test_consumes_the_password_so_a_retry_is_cancelled_and_reported(self):
        data = self.offer("wrong")
        self.pinentry(user_data=data)
        self.assertFalse((self.handoff / "password").exists())
        retry = self.pinentry(RETRY, user_data=data)
        self.assertIn(CANCELLED, retry.stdout)
        self.assertEqual(pins(retry.stdout), [])
        self.assertEqual((self.handoff / "rejected").read_text(), "wrong password\n")
        self.assertFalse(self.fallback_log.exists())

    def test_reports_a_prompt_it_cannot_answer(self):
        data = self.offer("right")
        self.pinentry(user_data=data)
        result = self.pinentry(TWO_STEP, user_data=data)
        self.assertIn(CANCELLED, result.stdout)
        self.assertEqual((self.handoff / "rejected").read_text(), "Authenticator App\n")

    def test_batch_cancels_without_a_dialog(self):
        result = self.pinentry(user_data="batch")
        self.assertIn(CANCELLED, result.stdout)
        self.assertFalse(self.fallback_log.exists())

    def test_another_client_gets_the_real_pinentry_and_leaves_the_handoff_alone(self):
        self.offer("theirs")
        result = self.pinentry(args=("--timeout", "0", "--ttyname", "/dev/pts/9"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.handoff / "password").read_text(), "theirs")

    def test_prompts_in_the_terminal_rbw_was_run_from(self):
        args = ("--timeout", "0", "--ttyname", "/dev/pts/9", "--display", ":0")
        result = self.pinentry(args=args)
        self.assertEqual(result.stdout, "OK terminal\n")
        self.assertEqual(self.fallback_log.read_text(), "terminal " + " ".join(args) + "\n")

    def test_the_terminal_prompt_finds_terminal_descriptions_from_the_profile(self):
        stub = Path(self.env["RBW_PINENTRY_TERMINAL"])
        stub.write_text(f'#!/bin/sh\necho "$TERMINFO_DIRS" > {self.fallback_log}\n')
        self.env["RBW_PINENTRY_TERMINFO"] = "/profile/share/terminfo"
        self.pinentry(args=("--ttyname", "/dev/pts/9"))
        self.assertEqual(self.fallback_log.read_text(), "/profile/share/terminfo\n")
        self.env["TERMINFO_DIRS"] = "/agent/terminfo"
        self.pinentry(args=("--ttyname", "/dev/pts/9"))
        self.assertEqual(self.fallback_log.read_text(), "/agent/terminfo:/profile/share/terminfo\n")

    def test_opens_a_dialog_only_without_a_terminal(self):
        args = ("--timeout", "0", "--display", ":0")
        result = self.pinentry(args=args)
        self.assertEqual(result.stdout, "OK graphical\n")
        self.assertEqual(self.fallback_log.read_text(), "graphical " + " ".join(args) + "\n")


class UnlockFile(Base):
    def setUp(self):
        super().setUp()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.calls = self.root / "rbw-calls"
        self.seen = self.root / "rbw-seen"
        self.state = self.root / "unlocked"
        self.prompts = self.root / "prompts"
        self.prompts.write_text("")
        # Stands in for rbw: `unlock` forwards PINENTRY_USER_DATA to the
        # pinentry as rbw does, retries the master password up to three times,
        # then sends the two-step prompt if `prompts` asks for it.
        stub = self.bin / "rbw"
        stub.write_text(textwrap.dedent(f"""\
            #!{sys.executable}
            import os, subprocess, sys
            from pathlib import Path
            sys.path.insert(0, {str(HERE)!r})
            from test_rbw import REQUEST, RETRY, TWO_STEP, pins
            Path({str(self.calls)!r}).open("a").write(" ".join(sys.argv[1:]) + "\\n")
            state = Path({str(self.state)!r})
            if sys.argv[1] == "unlocked":
                sys.exit(0 if state.exists() else 1)
            if sys.argv[1] != "unlock":
                sys.exit(2)
            handoff = Path(os.environ["PINENTRY_USER_DATA"].split(":", 1)[1])
            Path({str(self.seen)!r}).write_text(f"{{handoff}}\\n{{handoff.stat().st_mode & 0o777:o}}\\n")
            def ask(request):
                out = subprocess.run(["bash", {str(PINENTRY)!r}, "--timeout", "0"],
                                     input=request, capture_output=True, text=True).stdout
                got = pins(out)
                if not got:
                    print("failed to read password from pinentry: pinentry cancelled", file=sys.stderr)
                    sys.exit(1)
                return got[0]
            for attempt in range(3):
                if ask(RETRY if attempt else REQUEST) == "right":
                    break
            else:
                sys.exit(1)
            if Path({str(self.prompts)!r}).read_text() == "two-step":
                ask(TWO_STEP)
            state.touch()
            """))
        stub.chmod(0o755)
        self.env["PATH"] = f"{self.bin}:{self.env['PATH']}"
        self.secret = self.root / "secret"

    def unlock(self, password):
        self.secret.write_text(password)
        return subprocess.run(["bash", str(UNLOCK), str(self.secret)], env=self.env,
                              capture_output=True, text=True, timeout=20)

    def handoff(self):
        path, mode = self.seen.read_text().splitlines()
        return Path(path), mode

    def test_unlocks_with_the_password_from_the_file(self):
        result = self.unlock("right\n")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.state.exists())

    def test_hands_off_through_a_private_directory_it_removes(self):
        self.unlock("right")
        path, mode = self.handoff()
        self.assertEqual(mode, "700")
        self.assertTrue(path.is_relative_to(self.runtime))
        self.assertFalse(path.exists())

    def test_falls_back_to_the_temporary_directory(self):
        del self.env["XDG_RUNTIME_DIR"]
        self.env["TMPDIR"] = str(self.root)
        result = self.unlock("right")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.handoff()[0].is_relative_to(self.root))

    def test_a_wrong_password_fails_once_and_says_so(self):
        result = self.unlock("wrong")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("wrong master password", result.stderr)
        self.assertFalse(self.state.exists())
        self.assertFalse(self.fallback_log.exists())
        self.assertFalse(self.handoff()[0].exists())

    def test_names_a_further_prompt_it_could_not_answer(self):
        self.prompts.write_text("two-step")
        result = self.unlock("right")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Authenticator App", result.stderr)
        self.assertFalse(self.fallback_log.exists())

    def test_does_nothing_when_already_unlocked(self):
        self.state.touch()
        result = self.unlock("anything")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls.read_text(), "unlocked\n")

    def test_refuses_a_missing_file(self):
        result = subprocess.run(["bash", str(UNLOCK), str(self.root / "missing")], env=self.env,
                                capture_output=True, text=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.calls.exists())

    def test_never_prints_the_password(self):
        result = self.unlock("right")
        self.assertNotIn("right", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()

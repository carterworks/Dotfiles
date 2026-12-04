import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LINT = Path(__file__).with_name("repo-lint.py")

TODO = """# TODO

## Watch items

Temporary pins, each with its removal condition.

- [ ] `flake.nix`: drop the pin once upstream is fixed.

## Follow-up work

- [ ] Fix the frobnicator in `nix/hosts/scylla/default.nix` so that it stops eating the widgets every night.
- [x] Already done and kept for now.

## Awaiting a decision

- [ ] Delete the old snapshots?
"""


class TodoHistory(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.old = self.root / "old.md"
        self.old.write_text(TODO)

    def lint(self, new):
        (self.root / "TODO.md").write_text(new)
        return subprocess.run([sys.executable, "-I", LINT, self.root, "--todo-base", self.old], capture_output=True, text=True)

    def test_checked_off_passes(self):
        self.assertEqual(self.lint(TODO.replace("- [ ] Fix the frob", "- [x] Fix the frob")).returncode, 0)

    def test_reworded_tail_passes(self):
        self.assertEqual(self.lint(TODO.replace("every night.", "every night (see logs).")).returncode, 0)

    def test_deleted_open_item_fails(self):
        result = self.lint(TODO.replace("- [ ] Fix the frobnicator in `nix/hosts/scylla/default.nix` so that it stops eating the widgets every night.\n", ""))
        self.assertEqual(result.returncode, 1)
        self.assertIn("instead of marked [x]", result.stderr)

    def test_deleting_checked_items_and_decisions_passes(self):
        new = TODO.replace("- [x] Already done and kept for now.\n", "").replace("- [ ] Delete the old snapshots?\n", "")
        self.assertEqual(self.lint(new).returncode, 0)


class TreeRules(unittest.TestCase):
    def test_repository_passes(self):
        root = Path(__file__).resolve().parents[2]
        result = subprocess.run([sys.executable, "-I", LINT, root], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()

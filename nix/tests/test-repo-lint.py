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
        self.old.write_text(TODO.replace("- [ ] Fix the frob", "- [x] Fix the frob"))
        new = TODO.replace("- [ ] Fix the frobnicator in `nix/hosts/scylla/default.nix` so that it stops eating the widgets every night.\n", "")
        self.assertEqual(self.lint(new.replace("- [ ] Delete the old snapshots?\n", "")).returncode, 0)

    def test_checked_item_outliving_its_change_fails(self):
        done = TODO.replace("- [ ] Fix the frob", "- [x] Fix the frob")
        self.old.write_text(done)
        result = self.lint(done + "- [ ] Another task that this change adds to the list.\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("checked off in an earlier change", result.stderr)

    def test_a_change_that_leaves_todo_alone_passes(self):
        done = TODO.replace("- [ ] Fix the frob", "- [x] Fix the frob")
        self.old.write_text(done)
        self.assertEqual(self.lint(done).returncode, 0)


class TreeRules(unittest.TestCase):
    def tree(self, todo=TODO, docs=None):
        root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, root)
        (root / "agents/skills/personal").mkdir(parents=True)
        (root / "nix/hosts/scylla").mkdir(parents=True)
        (root / "nix/hosts/scylla/default.nix").write_text("{}")
        (root / "flake.nix").write_text("{}")
        (root / "nix/.gitignore").write_text("# local state\n*.tfstate\n")
        (root / "TODO.md").write_text(todo)
        (root / "docs").mkdir()
        readme = ""
        for name, text in (docs or {}).items():
            (root / "docs" / name).write_text(text)
            readme += f"- docs/{name}\n"
        (root / "README.md").write_text(readme)
        return subprocess.run([sys.executable, "-I", LINT, root], capture_output=True, text=True)

    def test_fixture_passes(self):
        result = self.tree(docs={"a.md": "# A\n\n## Real heading\n\nSee [b](b.md#the-b-part) and [here](#real-heading).\n", "b.md": "# B\n\n## The B part\n"})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_a_named_repository_path_must_exist(self):
        todo = TODO.replace("`nix/hosts/scylla/default.nix`", "`nix/hosts/scylla/gone.nix`")
        result = self.tree(todo, {"a.md": "Not repo paths: `~/x/y`, `users/carter`, `/etc/x`, `nix/*.nix`.\nIgnored state: `nix/hosts/scylla/x.tfstate`.\nNot ignored by name alone: `nix/hosts/gone/x.tfstate.txt`.\nStale: `nix/hosts/old/`.\n"})
        self.assertEqual(result.returncode, 1)
        self.assertIn("TODO.md:11: `nix/hosts/scylla/gone.nix` does not exist", result.stderr)
        self.assertIn("docs/a.md:4: `nix/hosts/old/` does not exist", result.stderr)
        self.assertIn("docs/a.md:3: `nix/hosts/gone/x.tfstate.txt` does not exist", result.stderr)
        self.assertEqual(result.stderr.count("does not exist"), 3, result.stderr)

    def test_a_link_anchor_must_be_a_heading(self):
        result = self.tree(docs={"a.md": "# A\n\n[b](b.md#gone) [self](#nope)\n", "b.md": "# B\n"})
        self.assertIn("docs/a.md:3: no heading for b.md#gone", result.stderr)
        self.assertIn("docs/a.md:3: no heading for #nope", result.stderr)

    def test_repository_passes(self):
        root = Path(__file__).resolve().parents[2]
        result = subprocess.run([sys.executable, "-I", LINT, root], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()

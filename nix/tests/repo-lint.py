"""Repository rules that used to live only in prose.

Usage: repo-lint.py SOURCE_TREE
       repo-lint.py SOURCE_TREE --todo-base OLD_TODO_MD   (CI, against the pushed-over TODO.md)
"""

import fnmatch
import re
import sys
from pathlib import Path

TODO_SECTIONS = ["Watch items", "Follow-up work", "Awaiting a decision"]
TODO_ITEM = re.compile(r"- \[( |x)\] (.+)")
TODO_MAX_ITEM = 450
LINK = re.compile(r"\]\(([^)\s]+)\)")
CODE = re.compile(r"`([^`\s]+)`")

errors = []


def fail(path, line, message):
    errors.append(f"{path}:{line}: {message}")


def lint_todo(root):
    path = root / "TODO.md"
    lines = path.read_text().splitlines()
    headings = [(n, l[3:]) for n, l in enumerate(lines, 1) if l.startswith("## ")]
    if [h for _, h in headings] != TODO_SECTIONS:
        fail("TODO.md", 1, f"sections must be exactly {TODO_SECTIONS}, found {[h for _, h in headings]}")
        return
    if not lines or lines[0] != "# TODO":
        fail("TODO.md", 1, "first line must be '# TODO'")
    section = None
    prose = 0
    for number, line in enumerate(lines[1:], 2):
        if line.startswith("## "):
            section, prose = line[3:], 0
            continue
        if not line.strip() or section is None:
            if line.strip():
                fail("TODO.md", number, "text before the first section")
            continue
        item = TODO_ITEM.fullmatch(line)
        if not item:
            prose += 1
            if prose > 1 or line.startswith(("-", "*", "#", "  ")):
                fail("TODO.md", number, "TODO.md holds tasks only: '- [ ] …' items (explanations go in docs/, ordered owner steps in docs/rollout.md)")
            continue
        done, text = item.group(1) == "x", item.group(2)
        if len(line) > TODO_MAX_ITEM:
            fail("TODO.md", number, f"item is {len(line)} characters; keep each to one or two lines (≤{TODO_MAX_ITEM}) and move detail to docs/")
        if section == "Watch items":
            if done:
                fail("TODO.md", number, "a resolved watch item is deleted, not checked off")
            if "`" not in text:
                fail("TODO.md", number, "a watch item names the file (or secret) it pins in backticks")
        if section == "Awaiting a decision" and not done and "?" not in text:
            fail("TODO.md", number, "an item awaiting a decision asks its question")


def todo_items(text, section):
    current, items = None, []
    for line in text.splitlines():
        if line.startswith("## "):
            current = line[3:]
        elif current == section and (item := TODO_ITEM.fullmatch(line)):
            items.append((item.group(1) == "x", item.group(2)))
    return items


def lint_todo_history(root, old_path):
    """A follow-up is checked off in the change that finishes it and deleted by the next change to TODO.md."""
    new_text, old_text = (root / "TODO.md").read_text(), Path(old_path).read_text()
    prefixes = {text[:60] for _, text in todo_items(new_text, "Follow-up work")}
    for done, text in todo_items(old_text, "Follow-up work"):
        if not done and text[:60] not in prefixes:
            fail("TODO.md", 1, f"open follow-up deleted instead of marked [x] (delete [x] items in a later change): {text[:80]}…")
        if done and text[:60] in prefixes and new_text != old_text:
            fail("TODO.md", 1, f"item checked off in an earlier change; delete it now: {text[:80]}…")


def lint_workflows(root):
    for path in sorted((root / ".github/workflows").glob("*.yml")):
        text = path.read_text()
        rel = path.relative_to(root)
        for number, line in enumerate(text.splitlines(), 1):
            for trigger in ("pull_request_target", "workflow_run"):
                if re.search(rf"\b{trigger}\b", line.split("#", 1)[0]):
                    fail(rel, number, f"{trigger} runs untrusted code with this repository's secrets")
        block = re.search(r"^permissions:(.*)\n((?:  .*\n)*)", text, re.M)
        scopes = dict(re.findall(r"^  ([\w-]+): (\w+)", block.group(2), re.M)) if block else {}
        if not block or not (block.group(1).strip() == "{}" or (scopes and set(scopes.values()) <= {"read", "none"})):
            fail(rel, 1, "top-level permissions must be '{}' or read-only scopes; grant writes per job")


def slugs(path):
    text = re.sub(r"^```.*?^```", "", path.read_text(), flags=re.M | re.S)
    return {re.sub(r"[^\w\- ]", "", h.strip().lower()).replace(" ", "-") for h in re.findall(r"^#+ (.+)$", text, re.M)}


def ignored(root, token):
    """Whether a .gitignore beside or above the path covers it, so it is local state."""
    target = root / token
    for directory in [target.parent, *target.parent.parents]:
        rules = directory / ".gitignore"
        if rules.is_file():
            relative = target.relative_to(directory).as_posix()
            for rule in (r.strip() for r in rules.read_text().splitlines()):
                if not rule or rule.startswith(("#", "!")):
                    continue
                pattern = rule.strip("/")
                if fnmatch.fnmatch(relative if "/" in pattern else target.name, pattern):
                    return True
        if directory == root:
            return False
    return False


def stale_paths(root, path, line, number):
    """A backticked path whose first segment is a top-level entry of the repository must exist."""
    tops = {entry.name for entry in root.iterdir()}
    for token in CODE.findall(line):
        token = token.rstrip(".,:;)")
        if "/" not in token or re.search(r"[*?<>${}#]", token) or token.split("/", 1)[0] not in tops:
            continue
        if not (root / token).exists() and not ignored(root, token):
            fail(path.relative_to(root), number, f"`{token}` does not exist")


def lint_docs(root):
    readme = root / "README.md"
    docs = sorted((root / "docs").glob("*.md"))
    for doc in docs:
        text = readme.read_text() if readme.exists() else ""
        if f"docs/{doc.name}" not in text:
            fail("README.md", 1, f"docs/{doc.name} is not linked from README.md")
    for path in [p for p in (readme, root / "AGENTS.md", root / "TODO.md") if p.exists()] + docs:
        for number, line in enumerate(path.read_text().splitlines(), 1):
            stale_paths(root, path, line, number)
            for target in LINK.findall(line):
                if re.match(r"[a-z]+:", target):
                    continue
                file, _, anchor = target.partition("#")
                linked = (path.parent / file) if file else path
                if not linked.exists():
                    fail(path.relative_to(root), number, f"dead link {target}")
                elif anchor and linked.suffix == ".md" and anchor not in slugs(linked):
                    fail(path.relative_to(root), number, f"no heading for {target}")


def lint_skills(root):
    for directory in sorted((root / "agents/skills/personal").iterdir()):
        skill = directory / "SKILL.md"
        rel = skill.relative_to(root)
        if not skill.is_file():
            fail(rel, 1, "every personal skill folder has a SKILL.md")
            continue
        head = skill.read_text().split("---")
        if len(head) < 3:
            fail(rel, 1, "SKILL.md starts with YAML frontmatter")
            continue
        fields = {k: v.strip().strip("'\"") for k, v in re.findall(r"^(\w[\w-]*): (.+)$", head[1], re.M)}
        if fields.get("name") != directory.name:
            fail(rel, 2, f"frontmatter name must be {directory.name!r}")
        if not fields.get("description"):
            fail(rel, 3, "frontmatter needs a description saying when to use the skill")


def main():
    root = Path(sys.argv[1])
    if sys.argv[2:3] == ["--todo-base"]:
        lint_todo_history(root, sys.argv[3])
        for error in errors:
            print(error, file=sys.stderr)
        return 1 if errors else 0
    lint_todo(root)
    lint_workflows(root)
    lint_docs(root)
    lint_skills(root)
    for error in errors:
        print(error, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())

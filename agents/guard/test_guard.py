import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

GUARD = Path(__file__).with_name("guard.py")


def run(payload):
    result = subprocess.run(
        [sys.executable, "-I", str(GUARD)],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
    )
    return result.returncode, result.stderr


def claude_bash(command, cwd="/"):
    return {"tool_name": "Bash", "tool_input": {"command": command}, "cwd": cwd}


def copilot_bash(command, cwd="/"):
    return {"toolName": "bash", "toolArgs": json.dumps({"command": command}), "cwd": cwd}


class Guard(unittest.TestCase):
    def assertDenied(self, payload, fragment):
        code, stderr = run(payload)
        self.assertEqual(code, 2, payload)
        self.assertIn(fragment, stderr)

    def assertAllowed(self, payload):
        code, stderr = run(payload)
        self.assertEqual(code, 0, (payload, stderr))

    def test_imperative_installs(self):
        for command in [
            "brew install jq",
            "pip install requests",
            "pip3 install --user requests",
            "python3 -m pip install requests",
            "sudo apt-get install -y jq",
            "npm install -g typescript",
            "pnpm add --global tsx",
            "yarn global add tsx",
            "cargo install ripgrep",
            "pipx install black",
            "nix-env -iA nixpkgs.jq",
            "nix profile install nixpkgs#jq",
            "cd /tmp && FOO=1 brew install jq",
            "echo ok; pip install x",
        ]:
            with self.subTest(command=command):
                self.assertDenied(claude_bash(command), "uv run")
                self.assertDenied(copilot_bash(command), "uv run")

    def test_sanctioned_tools(self):
        for command in [
            "uv run --with requests python x.py",
            "uv pip install -e .",
            "nix shell nixpkgs#jq --command jq .",
            "uvx ruff check",
            "pnpm dlx tsx a.ts",
            "pnpm install",
            "brew list",
            "echo 'pip install requests'",
            "git commit -m 'brew install jq is banned'",
            "podman run --rm alpine true",
            "pkill -f '[h]yprland'",
            "pkill hyprland",
            "kill 1234",
        ]:
            with self.subTest(command=command):
                self.assertAllowed(claude_bash(command))

    def test_wrapped_and_nested(self):
        for command in [
            "sudo -u root brew install jq",
            "env -u FOO brew install jq",
            "nice -n 10 cargo install foo",
            "nix --extra-experimental-features nix-command profile install nixpkgs#hello",
            "bash -c \"npm install -g foo\"",
            "sh -c 'pip install x'",
        ]:
            with self.subTest(command=command):
                self.assertDenied(claude_bash(command), "uv run")
        self.assertDenied(claude_bash("pkill --full foo"), "[p]attern")

    def test_not_commands(self):
        for command in [
            "cat > notes.sh <<'EOF'\nnpm ci\ndocker run x\nEOF",
            "cat <<X\npip install requests\nX\necho done",
            "command -v docker",
            "command -v npx || echo missing",
            "pkill -f -u carter '[f]oo'",
        ]:
            with self.subTest(command=command):
                self.assertAllowed(claude_bash(command))
        self.assertDenied(claude_bash("cat <<'X'\nhi\nX\ndocker ps"), "podman")

    def test_malformed_payloads_allow(self):
        for payload in [[], "x", {"toolName": "bash", "toolArgs": "\"ls\""}, {"toolName": "bash", "toolArgs": "[1]"}, {"tool_name": "Bash", "tool_input": "ls"}]:
            with self.subTest(payload=payload):
                code, stderr = run(payload)
                self.assertEqual(code, 0, stderr)
                self.assertEqual(stderr, "")

    def test_docker(self):
        self.assertDenied(claude_bash("docker run alpine"), "podman")
        self.assertDenied(claude_bash("sudo docker ps"), "podman")

    def test_npm_without_lockfile(self):
        with tempfile.TemporaryDirectory() as root:
            os.mkdir(os.path.join(root, ".git"))
            sub = os.path.join(root, "pkg")
            os.mkdir(sub)
            self.assertDenied(claude_bash("npx prettier .", sub), "pnpm dlx")
            self.assertDenied(claude_bash("npm test", root), "pnpm")
            Path(root, "package-lock.json").write_text("{}")
            self.assertAllowed(claude_bash("npx prettier .", sub))
            self.assertAllowed(claude_bash("npm test", root))

    def test_pkill(self):
        self.assertDenied(claude_bash("pkill -f hyprland"), "[p]attern")
        self.assertDenied(claude_bash("sudo pkill -9 -f 'python server.py'"), "saved PID")
        self.assertAllowed(claude_bash("pkill -f '[p]ython server.py'"))

    def test_pkill_bracket_still_matching_own_command(self):
        for command in [
            "pkill -f '[f]1c-head'; ./build/f1c-head &",
            "cd /x/f1c-head && pkill -f '[f]1c-head'",
            "bash -c \"pkill -f '[v]ite'; vite --port 5173\"",
        ]:
            with self.subTest(command=command):
                self.assertDenied(claude_bash(command), "own command")
        self.assertAllowed(claude_bash("pkill -f '[f]1c-head'; sleep 1"))
        self.assertAllowed(claude_bash("pkill -f '[unclosed'"))

    def test_github_fetch(self):
        for url in [
            "https://github.com/o/r/blob/main/x",
            "https://raw.githubusercontent.com/o/r/main/x",
            "https://api.github.com/repos/o/r",
        ]:
            with self.subTest(url=url):
                self.assertDenied({"tool_name": "WebFetch", "tool_input": {"url": url, "prompt": "x"}}, "gh api")
                self.assertDenied({"toolName": "web_fetch", "toolArgs": json.dumps({"url": url})}, "gh api")
        self.assertAllowed({"tool_name": "WebFetch", "tool_input": {"url": "https://docs.github.io/x", "prompt": "x"}})
        self.assertAllowed({"tool_name": "WebFetch", "tool_input": {"url": "https://example.com/github.com", "prompt": "x"}})

    def test_other_tools_and_bad_input(self):
        self.assertAllowed({"tool_name": "Read", "tool_input": {"file_path": "/etc/hosts"}})
        self.assertAllowed({"tool_name": "Bash", "tool_input": {"command": "echo 'unterminated"}})
        code = subprocess.run([sys.executable, "-I", str(GUARD)], input="not json", capture_output=True, text=True).returncode
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()

"""PreToolUse guard for Claude Code and Copilot CLI.

Reads one hook payload on stdin. Exits 2 with the reason on stderr to deny the
tool call, 0 to allow it. The reason is the only place each rule's guidance is
written, so an agent sees it exactly when it breaks the rule.
"""

import json
import os
import re
import shlex
import sys
from urllib.parse import urlparse

INSTALL_HINT = (
    "Never install packages imperatively. Run Python through `uv run python …` "
    "or `uv run --with <pkg> python …`, a missing CLI through "
    "`nix shell nixpkgs#<pkg> --command …` (or `uvx` / `pnpm dlx`), and declare "
    "tools a project needs in a Nix dev flake, a uv project or a pnpm project."
)

WRAPPERS = {
    "sudo": {"-u", "-g", "-C", "-h", "-p", "-r", "-t", "-U", "-D"},
    "doas": {"-u", "-C"},
    "env": {"-u", "-C", "-S"},
    "nice": {"-n"},
    "time": {"-f", "-o"},
    "exec": {"-a"},
    "xargs": {"-I", "-n", "-P", "-L", "-d", "-s", "-a", "-E"},
    "nohup": set(),
    "command": set(),
}
SHELLS = {"bash", "sh", "zsh", "dash", "fish"}
PKILL_VALUE_FLAGS = {"-u", "-U", "-g", "-G", "-t", "-P", "-s", "--uid", "--euid", "--group", "--parent", "--session", "--terminal", "--signal"}
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1")
SEPARATORS = {";", "&&", "||", "|", "|&", "&", "(", ")", "\n"}
GITHUB_HOSTS = {"github.com", "www.github.com", "api.github.com", "raw.githubusercontent.com", "gist.github.com", "gist.githubusercontent.com"}


def strip_heredocs(script):
    kept, terminator = [], None
    for line in script.split("\n"):
        if terminator is not None:
            if line.strip() == terminator:
                terminator = None
            continue
        kept.append(line)
        match = HEREDOC.search(line)
        if match:
            terminator = match.group(2)
    return "\n".join(kept)


def simple_commands(script):
    lexer = shlex.shlex(strip_heredocs(script).replace("\n", " ; "), posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    command = []
    try:
        tokens = list(lexer)
    except ValueError:
        tokens = script.split()
    for token in tokens:
        if token in SEPARATORS or set(token) <= set(";&|()"):
            if command:
                yield command
            command = []
        else:
            command.append(token)
    if command:
        yield command


def strip_prefix(argv):
    while argv:
        head = argv[0]
        if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", head):
            argv = argv[1:]
        elif os.path.basename(head) in WRAPPERS:
            takes_value = WRAPPERS[os.path.basename(head)]
            if os.path.basename(head) == "command" and any(a in ("-v", "-V") for a in argv[1:2]):
                return []
            argv = argv[1:]
            while argv and argv[0].startswith("-"):
                argv = argv[2:] if argv[0] in takes_value else argv[1:]
        else:
            break
    return argv


def has_npm_lockfile(cwd):
    directory = os.path.abspath(cwd or ".")
    while True:
        if os.path.exists(os.path.join(directory, "package-lock.json")):
            return True
        if os.path.exists(os.path.join(directory, ".git")):
            return False
        parent = os.path.dirname(directory)
        if parent == directory:
            return False
        directory = parent


def check_argv(argv, cwd, script=""):
    argv = strip_prefix(argv)
    if not argv:
        return None
    program = os.path.basename(argv[0])
    args = argv[1:]
    words = [a for a in args if not a.startswith("-")]
    verb = words[0] if words else ""
    is_global = "-g" in args or "--global" in args

    if program in SHELLS and "-c" in args:
        inner = args[args.index("-c") + 1 : args.index("-c") + 2]
        for nested in simple_commands(inner[0] if inner else ""):
            reason = check_argv(nested, cwd, script)
            if reason:
                return reason

    if program == "brew" and verb in {"install", "reinstall", "upgrade", "tap"}:
        return INSTALL_HINT
    if re.fullmatch(r"pip[0-9.]*", program) and verb == "install":
        return INSTALL_HINT
    if re.fullmatch(r"python[0-9.]*", program) and args[:3] in (["-m", "pip", "install"],):
        return INSTALL_HINT
    if program in {"pipx", "cargo", "go", "gem"} and verb == "install":
        return INSTALL_HINT
    if program in {"apt", "apt-get", "dnf", "yum", "port"} and verb == "install":
        return INSTALL_HINT
    if program == "pacman" and any(a.startswith("-S") for a in args):
        return INSTALL_HINT
    if program == "nix-env" and any(a == "--install" or re.fullmatch(r"-i\w*", a) for a in args):
        return INSTALL_HINT
    if program == "nix" and any(args[i : i + 2] in (["profile", "install"], ["profile", "add"]) for i in range(len(args))):
        return INSTALL_HINT
    if program in {"npm", "pnpm", "yarn", "bun"} and is_global and verb in {"i", "install", "add"}:
        return INSTALL_HINT
    if program == "yarn" and args[:2] == ["global", "add"]:
        return INSTALL_HINT
    if program in {"docker", "docker-compose"}:
        return "Use `podman` (or `podman compose`) instead of `docker`."
    if program in {"npm", "npx"} and not has_npm_lockfile(cwd):
        return (
            "This project has no package-lock.json, so use `pnpm` / `pnpm dlx` "
            "instead of `npm` / `npx`."
        )
    if program == "pkill" and any(a in ("-f", "--full") or re.fullmatch(r"-[a-z]*f[a-z]*", a) for a in args):
        operands = [a for i, a in enumerate(args) if not a.startswith("-") and args[i - 1] not in PKILL_VALUE_FLAGS | {"-signal"}]
        if not operands or not operands[-1].startswith("["):
            return (
                "`pkill -f <pattern>` can match its own wrapper shell and kill it. "
                "Kill a saved PID, or bracket the first character: `pkill -f \"[p]attern\"`."
            )
        if matches_own_command(operands[-1], script):
            return (
                f"`pkill -f {shlex.quote(operands[-1])}` still matches this command's own text "
                "(the wrapper shell's command line), so it would kill itself. "
                "Kill a saved PID, or run the pkill in its own command."
            )
    return None


def matches_own_command(pattern, script):
    try:
        return re.search(pattern, script) is not None
    except re.error:
        return False


def check_url(url):
    host = (urlparse(url).hostname or "").lower()
    if host in GITHUB_HOSTS:
        return "Read GitHub with `gh` / `gh api` (raw files: `gh api repos/O/R/contents/PATH -H 'Accept: application/vnd.github.raw'`), not a web fetch."
    return None


def normalise(payload):
    """Return (tool, arguments, cwd) from a Claude Code or Copilot CLI payload."""
    if "tool_name" in payload:
        return payload["tool_name"], payload.get("tool_input"), payload.get("cwd")
    arguments = payload.get("toolArgs")
    if isinstance(arguments, str):
        try:
            arguments = json.loads(arguments)
        except json.JSONDecodeError:
            arguments = None
    return payload.get("toolName", ""), arguments, payload.get("cwd")


def decide(payload):
    if not isinstance(payload, dict):
        return None
    tool, arguments, cwd = normalise(payload)
    if not isinstance(arguments, dict) or not isinstance(tool, str):
        return None
    name = tool.lower()
    if name in {"bash", "shell", "powershell"} or "command" in arguments:
        for argv in simple_commands(str(arguments.get("command", ""))):
            reason = check_argv(argv, cwd, str(arguments.get("command", "")))
            if reason:
                return reason
    if "fetch" in name and "url" in arguments:
        return check_url(str(arguments["url"]))
    return None


def main():
    try:
        payload = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    try:
        reason = decide(payload)
    except Exception:
        # A guard bug must never block work or look like a deny.
        return 0
    if reason:
        print(reason, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

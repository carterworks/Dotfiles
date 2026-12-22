import base64
import hashlib
import re
import sys
import tomllib
from pathlib import Path

root = Path(sys.argv[1])
store = root / "secrets/fnox.toml"
SECRET_KEY = b"AGE-SECRET" + b"-KEY-"
RECIPIENT = re.compile(r"age1[02-9ac-hj-np-z]{58}|age1pq1[02-9ac-hj-np-z]{1952}|ssh-ed25519 AAAA[\w+/=]+( \S+)?")
AGE_FILE = re.compile(rb"age-encryption\.org/v1\n(->.*?\n)--- [\w+/]{43}\n.{32,}", re.S)
errors = []


def expected_stanza(recipient):
    if recipient.startswith("ssh-ed25519 "):
        digest = hashlib.sha256(base64.b64decode(recipient.split()[1])).digest()
        return "ssh-ed25519 " + base64.b64encode(digest[:4]).decode().rstrip("=")
    return "mlkem768x25519" if recipient.startswith("age1pq1") else "X25519"


def stanzas(value):
    header, _, body = value.removeprefix("fnox-age-batch-v1:").partition(":")
    base64.b64decode(body, validate=True)
    age_file = AGE_FILE.fullmatch(base64.b64decode(header, validate=True))
    if not age_file:
        raise ValueError
    found = re.findall(r"^-> (X25519|mlkem768x25519|ssh-ed25519 \S+|(?!\S+-grease\b)\S+)", age_file[1].decode(), re.M)
    return sorted(found)


raw = store.read_text()
config = tomllib.loads(raw)
if "#" in raw or set(config) != {"default_provider", "providers", "secrets"}:
    errors.append("the store holds only default_provider, providers and secrets, with no comments")
if config.get("default_provider") != "admin":
    errors.append("default_provider must stay admin")
for name, provider in config["providers"].items():
    recipients = provider.get("recipients") or [""]
    if set(provider) != {"type", "recipients"} or not all(RECIPIENT.fullmatch(r) for r in recipients):
        errors.append(f"provider {name}: only type and public-key recipients")
for name, secret in config["secrets"].items():
    try:
        recipients = config["providers"][secret["provider"]]["recipients"]
        valid = set(secret) == {"provider", "value"} and stanzas(secret["value"]) == sorted(map(expected_stanza, recipients))
    except (KeyError, ValueError):
        valid = False
    if not valid:
        errors.append(f"secret {name}: not age ciphertext for exactly its provider's recipients")

for path in root.rglob("*"):
    if ".git" in path.parts or path == store or path.is_symlink() or not path.is_file():
        continue
    if SECRET_KEY in path.read_bytes():
        errors.append(f"{path.relative_to(root)}: contains an age secret key")
    if re.fullmatch(r"\.?fnox(\..+)?\.toml", path.name):
        errors.append(f"{path.relative_to(root)}: a second fnox store")

sys.exit("\n".join(errors) or 0)

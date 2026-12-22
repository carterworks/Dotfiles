import base64
import re
import sys
import tomllib
from pathlib import Path

root = Path(sys.argv[1])
store = root / "secrets/fnox.toml"
AGE = b"age-encryption.org/v1\n"
SECRET_KEY = b"AGE-SECRET" + b"-KEY-"
RECIPIENT = re.compile(r"age1[02-9ac-hj-np-z]{58}|age1pq1[02-9ac-hj-np-z]{1952}|ssh-ed25519 AAAA[\w+/=]+( \S+)?")
errors = []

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
        header, _, body = secret["value"].removeprefix("fnox-age-batch-v1:").partition(":")
        base64.b64decode(body, validate=True)
        encrypted = base64.b64decode(header, validate=True).startswith(AGE)
    except (KeyError, ValueError):
        encrypted = False
    if not encrypted or set(secret) != {"provider", "value"} or secret["provider"] not in config["providers"]:
        errors.append(f"secret {name}: not age ciphertext for a declared provider")

for path in root.rglob("*"):
    if ".git" in path.parts or path == store or path.is_symlink() or not path.is_file():
        continue
    if SECRET_KEY in path.read_bytes():
        errors.append(f"{path.relative_to(root)}: contains an age secret key")
    if re.fullmatch(r"\.?fnox(\..+)?\.toml", path.name):
        errors.append(f"{path.relative_to(root)}: a second fnox store")

sys.exit("\n".join(errors) or 0)

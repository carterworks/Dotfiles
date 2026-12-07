"""Fail when a Raspberry Pi resource loses its prevent_destroy or import block.

Every resource in infra/raspberrypi/ changes a running host: the CUPS drop-in,
distribution packages and system units. Protect all of them, so removing a
block or a for_each entry is refused instead of applied, and require an import
block for each, so a rebuilt state re-imports the host instead of creating
duplicates. A new linux_* resource must be added to PROTECTED.

The HCL block parser lives in truenas-protected.py so both checks read
lifecycle blocks the same way; only the list differs. The check passes that
path because Nix puts each file in the store on its own.

Usage: raspberrypi-protected.py <repository root> [parser path]
"""

import importlib.util
import re
import sys
from pathlib import Path

PROTECTED = {
    ("linux_file", "cups_service_override"),
    ("linux_package", "this"),
    ("linux_systemd_unit", "this"),
}

IMPORT_TARGET = re.compile(r"^\s*to\s*=\s*([A-Za-z0-9_]+\.[A-Za-z0-9_]+)", re.MULTILINE)


def tofu_parser(path):
    spec = importlib.util.spec_from_file_location("truenas_protected", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main(root, parser_path):
    parser = tofu_parser(parser_path)
    found, errors, targets = {}, [], set()
    for path in sorted((Path(root) / "infra" / "raspberrypi").glob("*.tf")):
        text = path.read_text()
        blanked = parser.blank(text)
        for match in re.finditer(r"\bimport\s*\{", blanked):
            body = blanked[match.end():parser.matching(blanked, match.end() - 1)]
            targets.update(IMPORT_TARGET.findall(body))
        for address, body in parser.blocks(text):
            if address in found:
                errors.append(f"{'.'.join(address)} is declared twice")
            found[address] = body

    for address in sorted(PROTECTED - found.keys()):
        errors.append(f"{'.'.join(address)} is missing; deleting its block removes what it manages")
    for address in sorted(PROTECTED & found.keys()):
        name = ".".join(address)
        if not parser.protected(found[address]):
            errors.append(f"{name} has no lifecycle {{ prevent_destroy = true }}")
        if name not in targets:
            errors.append(f"{name} has no import block; a rebuilt state would create it")
    for address in sorted(found.keys() - PROTECTED):
        if address[0].startswith("linux_"):
            errors.append(f"{'.'.join(address)} is not in PROTECTED in {Path(__file__).name}")

    for error in errors:
        print(f"raspberrypi-protected: {error}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    default = Path(__file__).with_name("truenas-protected.py")
    sys.exit(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else default))

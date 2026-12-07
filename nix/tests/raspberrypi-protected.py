"""Fail when a Raspberry Pi resource loses its prevent_destroy.

Every resource in infra/raspberrypi/ changes a running host: the CUPS drop-in,
distribution packages and system units. Protect all of them, so removing a
block or a for_each entry is refused instead of applied. A new linux_* resource
must be added to PROTECTED.

The HCL block parser lives in truenas-protected.py so both checks read
lifecycle blocks the same way; only the list differs. The check passes that
path because Nix puts each file in the store on its own.

Usage: raspberrypi-protected.py <repository root> [parser path]
"""

import importlib.util
import sys
from pathlib import Path

PROTECTED = {
    ("linux_file", "cups_service_override"),
    ("linux_package", "this"),
    ("linux_systemd_unit", "this"),
}


def tofu_parser(path):
    spec = importlib.util.spec_from_file_location("truenas_protected", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main(root, parser_path):
    parser = tofu_parser(parser_path)
    found, errors = {}, []
    for path in sorted((Path(root) / "infra" / "raspberrypi").glob("*.tf")):
        for address, body in parser.blocks(path.read_text()):
            if address in found:
                errors.append(f"{'.'.join(address)} is declared twice")
            found[address] = body

    for address in sorted(PROTECTED - found.keys()):
        errors.append(f"{'.'.join(address)} is missing; deleting its block removes what it manages")
    for address in sorted(PROTECTED & found.keys()):
        if not parser.protected(found[address]):
            errors.append(f"{'.'.join(address)} has no lifecycle {{ prevent_destroy = true }}")
    for address in sorted(found.keys() - PROTECTED):
        if address[0].startswith("linux_"):
            errors.append(f"{'.'.join(address)} is in neither list in {Path(__file__).name}")

    for error in errors:
        print(f"raspberrypi-protected: {error}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    default = Path(__file__).with_name("truenas-protected.py")
    sys.exit(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else default))

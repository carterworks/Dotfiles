import re
import sys
from pathlib import Path

DISPOSABLE = set("""
alert_policy app_registry audit_config catalog_config docker_config ftp_config mail network_config
nfs_config ntp_server replication_config resilver_config service smb_config snmp_config ssh_config
system_advanced system_dataset system_general tn_connect_config truecommand_config twofactor_auth ups_config
download.beszel_agent archive_extract.beszel_agent file.beszel_token file.beszel_agent_service
systemd_unit.beszel_agent
""".split())
PROTECTED = {
    "truenas": set("""
pool.this dataset.this filesystem_acl.nfs4 filesystem_acl.vm_data nfs_share.this smb_share.this group.this
user.this periodic_snapshot_task.this scrub_task.this cronjob.this alert_service.snmp_trap alert_service.email
network_interface.enp6s18 app.tailscale certificate.default privilege.this smb_share_acl.this
""".split()),
    "raspberrypi": {"file.cups_service_override", "package.this", "systemd_unit.this"},
}
RESOURCE = re.compile(r'^[ \t]*resource\s+"(?:truenas|linux)_(\w+)"\s+"(\w+)"\s*\{(.*?)^\}', re.M | re.S)
GUARD = re.compile(r"^  lifecycle \{\n(?:    .*\n)*?    prevent_destroy = true\n", re.M)
errors = []

for stack, expected in PROTECTED.items():
    text = "\n".join(p.read_text() for p in sorted((Path(sys.argv[1]) / "infra" / stack).glob("*.tf")))
    found = {f"{kind}.{name}": body for kind, name, body in RESOURCE.findall(text)}
    guarded = {address for address, body in found.items() if GUARD.search(body)}
    for address in sorted(expected - guarded):
        errors.append(f"{stack}: {address} is gone or lost prevent_destroy")
    for address in sorted(found.keys() - expected):
        if DISPOSABLE.isdisjoint({address, address.split(".")[0]}):
            errors.append(f"{stack}: list {address} as protected or disposable")

imports = set(re.findall(r"^  to\s*= linux_([\w.]+)", text, re.M))
errors += [f"raspberrypi: {a} has no import block" for a in sorted(PROTECTED["raspberrypi"] - imports)]
sys.exit("\n".join(errors) or 0)

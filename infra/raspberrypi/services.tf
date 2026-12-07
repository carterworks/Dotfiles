locals {
  # Whether each unit starts at boot and runs now, as found on 2026-12-07.
  # ipp-usb has no [Install] section (udev starts it when the printer is
  # plugged in), so `enabled` is left unset: systemd reports it as static and
  # refuses to enable it.
  services = {
    avahi-daemon  = { enabled = true, active = true }
    cups          = { enabled = true, active = true }
    ipp-usb       = { enabled = null, active = true }
    obsidian-sync = { enabled = true, active = true }
    tailscaled    = { enabled = true, active = true }
  }
}

import {
  for_each = local.services
  to       = linux_systemd_unit.this[each.key]
  id       = "${each.key}.service"
}

# No `triggers`: a no-op plan must not restart anything, and in particular must
# not restart the print server. When the CUPS drop-in changes, restart cups by
# hand (see docs/raspberrypi.md).
resource "linux_systemd_unit" "this" {
  for_each = local.services

  name    = "${each.key}.service"
  enabled = each.value.enabled
  active  = each.value.active
  masked  = false

  lifecycle {
    prevent_destroy = true
  }
}

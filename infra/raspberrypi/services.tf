locals {
  # Whether each unit starts at boot and runs now, as found on 2026-12-07.
  # ipp-usb is not here: udev starts it when the printer is plugged in and it
  # exits when the printer disconnects, so its run state follows the hardware.
  # Managing `active` would report drift whenever the printer is switched off
  # and would start a daemon with no printer attached. The package is managed.
  services = {
    avahi-daemon  = { enabled = true, active = true }
    cups          = { enabled = true, active = true }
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

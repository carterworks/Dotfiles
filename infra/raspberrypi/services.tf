locals {
  services = {
    avahi-daemon = { enabled = true, active = true }
    cups         = { enabled = true, active = true }
    tailscaled   = { enabled = true, active = true }
  }
}

import {
  for_each = local.services
  to       = linux_systemd_unit.this[each.key]
  id       = "${each.key}.service"
}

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

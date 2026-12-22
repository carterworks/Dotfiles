locals {
  packages = toset([
    "avahi-daemon",
    "cups",
    "cups-bsd",
    "cups-client",
    "cups-daemon",
    "ipp-usb",
    "tailscale",
  ])
}

import {
  for_each = local.packages
  to       = linux_package.this[each.key]
  id       = each.key
}

resource "linux_package" "this" {
  for_each = local.packages

  name = each.key

  lifecycle {
    prevent_destroy = true
  }
}

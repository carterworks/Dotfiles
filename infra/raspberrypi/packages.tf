locals {
  # Distribution packages the host already has. No version is set, so any
  # installed version is accepted and an apply never upgrades them.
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

# Destroying a linux_package removes it only when the resource installed it, so
# these stay put even after a state loss or a destroy.
resource "linux_package" "this" {
  for_each = local.packages

  name = each.key

  lifecycle {
    prevent_destroy = true
  }
}

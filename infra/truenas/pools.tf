locals {
  pools = {
    reservoir = {
      id       = 1
      autotrim = false
      data     = [{ type = "RAIDZ1", disks = ["sdc", "sdd", "sdb"] }]
    }
    river-rapid = {
      id       = 2
      autotrim = true
      data     = [{ type = "STRIPE", disks = ["nvme0n1"] }]
    }
  }
}

import {
  for_each = local.pools
  to       = truenas_pool.this[each.key]
  id       = each.value.id
}

# Never set force_destroy.
resource "truenas_pool" "this" {
  for_each = local.pools

  name          = each.key
  autotrim      = each.value.autotrim
  checksum      = "ON"
  deduplication = "OFF"
  force_destroy = false
  topology = {
    data  = each.value.data
    cache = []
    log   = []
    spare = []
  }

  lifecycle {
    prevent_destroy = true
  }
}

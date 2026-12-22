resource "linux_file" "cups_service_override" {
  path = "/etc/systemd/system/cups.service.d/override.conf"

  content = <<-EOT
    [Service]
    Type=simple
    ExecStart=
    ExecStart=/usr/sbin/cupsd -f
  EOT

  owner = "root"
  group = "root"
  mode  = "0644"

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = linux_file.cups_service_override
  id = "/etc/systemd/system/cups.service.d/override.conf"
}

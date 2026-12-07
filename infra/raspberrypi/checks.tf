# Nothing manages the CUPS queue: no provider we can safely adopt does. These
# read-only checks run on every plan and fail it when the parts that make the
# print server work disappear, so they are not silently unmanaged.

data "linux_command" "print_queue" {
  command       = "lpstat -p Epson_ET_2988 >/dev/null && lpoptions -p Epson_ET_2988 | tr ' ' '\\n' | grep -qx 'printer-is-shared=true'"
  allow_failure = true

  lifecycle {
    postcondition {
      condition     = self.exit_code == 0
      error_message = "CUPS no longer reports the shared Epson_ET_2988 queue."
    }
  }
}

data "linux_command" "cups_listener" {
  command       = "ss -lntH | awk '$4 ~ /:631$/ && $4 !~ /^(127\\.|\\[::1\\])/ { found = 1 } END { exit(found ? 0 : 1) }'"
  allow_failure = true

  lifecycle {
    postcondition {
      condition     = self.exit_code == 0
      error_message = "cupsd is not listening on a non-loopback address on TCP port 631, so the LAN cannot print."
    }
  }
}

data "linux_command" "cups_on_demand" {
  command       = "test -r /etc/cups/cupsd.conf && ! grep -qE '^[[:space:]]*IdleExitTimeout' /etc/cups/cupsd.conf"
  allow_failure = true

  lifecycle {
    postcondition {
      condition     = self.exit_code == 0
      error_message = "cupsd.conf sets IdleExitTimeout again; the on-demand exit may return."
    }
  }
}

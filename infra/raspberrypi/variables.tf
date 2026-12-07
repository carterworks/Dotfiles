variable "state_passphrase" {
  description = "Encrypts state and plan files (fnox: RASPBERRYPI_TOFU_STATE_PASSPHRASE)."
  type        = string
  sensitive   = true
}

variable "fleet" {
  description = "Shared values from nix/lib/fleet.nix (lan), passed by the wrapper."
  type = object({
    lan = object({ raspberrypi = string })
  })
}

variable "ssh_private_key_path" {
  description = "Private key the provider reads to log in as carter; set by the wrapper."
  type        = string
}

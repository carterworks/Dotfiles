variable "state_passphrase" {
  description = "Encrypts state and plan files (fnox: RASPBERRYPI_TOFU_STATE_PASSPHRASE)."
  type        = string
  sensitive   = true
}

variable "beszel_token" {
  description = "The Beszel agent's token for the hub (fnox: BESZEL_TOKEN_RASPBERRYPI)."
  type        = string
  sensitive   = true
}

variable "fleet" {
  description = "Shared values from nix/lib/fleet.nix, passed by the wrapper."
  type = object({
    lan           = object({ raspberrypi = string })
    tailnetDomain = string
    beszelHubKey  = string
  })
}

variable "ssh_private_key_path" {
  description = "Private key the provider reads to log in as carter; set by the wrapper."
  type        = string
}

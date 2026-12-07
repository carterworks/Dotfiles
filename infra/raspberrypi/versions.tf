terraform {
  required_version = ">= 1.11"

  required_providers {
    linux = {
      source  = "labbs/linux"
      version = "1.3.0"
    }
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "linux" {
  mode = "ssh"
  sudo = true

  ssh = {
    host                 = var.fleet.lan.raspberrypi
    user                 = "carter"
    private_key_path     = var.ssh_private_key_path
    connect_max_attempts = 1
  }
}

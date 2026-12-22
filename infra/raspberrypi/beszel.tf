locals {
  # Keep level with the hub, which is nixpkgs' beszel on prostagma.
  beszel_version = "0.21.2"
  beszel_sha256  = "4f5dcea27c3f9e2ba30218e7d7039f4df548ded1c470df9eefe00975722aad13"
  beszel_dir     = "/opt/beszel-agent"
}

resource "linux_download" "beszel_agent" {
  url    = "https://github.com/henrygd/beszel/releases/download/v${local.beszel_version}/beszel-agent_linux_arm64.tar.gz"
  path   = "${local.beszel_dir}/beszel-agent_linux_arm64-${local.beszel_version}.tar.gz"
  sha256 = local.beszel_sha256
  owner  = "root"
  group  = "root"
  mode   = "0644"

  lifecycle {
    create_before_destroy = true
  }
}

resource "linux_archive_extract" "beszel_agent" {
  source      = linux_download.beszel_agent.path
  destination = "${local.beszel_dir}/${local.beszel_version}"
  triggers    = { sha256 = linux_download.beszel_agent.sha256 }

  lifecycle {
    create_before_destroy = true
  }
}

resource "linux_file" "beszel_token" {
  path    = "/etc/beszel-agent/token"
  content = var.beszel_token
  owner   = "root"
  group   = "root"
  mode    = "0600"
}

resource "linux_file" "beszel_agent_service" {
  path  = "/etc/systemd/system/beszel-agent.service"
  owner = "root"
  group = "root"
  mode  = "0644"

  content = <<-EOT
    [Unit]
    Description=Beszel agent
    Wants=network-online.target
    After=network-online.target tailscaled.service

    [Service]
    Type=simple
    ExecStart=${linux_archive_extract.beszel_agent.destination}/beszel-agent
    Environment="KEY=${var.fleet.beszelHubKey}"
    Environment=HUB_URL=https://beszel.${var.fleet.tailnetDomain}
    Environment=DISABLE_SSH=true
    Environment=SKIP_SYSTEMD=true
    Environment=DATA_DIR=/var/lib/beszel-agent
    Environment=TOKEN_FILE=%d/token
    LoadCredential=token:${linux_file.beszel_token.path}
    Restart=on-failure
    RestartSec=30s

    DynamicUser=yes
    StateDirectory=beszel-agent
    UMask=0027
    AmbientCapabilities=
    CapabilityBoundingSet=
    NoNewPrivileges=yes
    LockPersonality=yes
    PrivateDevices=yes
    PrivateTmp=yes
    PrivateUsers=yes
    ProtectClock=yes
    ProtectControlGroups=strict
    ProtectHome=read-only
    ProtectHostname=yes
    ProtectKernelLogs=yes
    ProtectKernelModules=yes
    ProtectKernelTunables=yes
    ProtectSystem=strict
    RestrictRealtime=yes
    RestrictSUIDSGID=yes
    SystemCallArchitectures=native
    SystemCallErrorNumber=EPERM
    SystemCallFilter=@system-service

    [Install]
    WantedBy=multi-user.target
  EOT
}

resource "linux_systemd_unit" "beszel_agent" {
  name              = "beszel-agent.service"
  enabled           = true
  active            = true
  masked            = false
  daemon_reload     = true
  revert_on_destroy = true

  triggers = {
    unit   = linux_file.beszel_agent_service.sha256
    token  = linux_file.beszel_token.sha256
    binary = linux_archive_extract.beszel_agent.id
  }
}

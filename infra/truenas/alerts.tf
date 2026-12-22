import {
  to = truenas_mail.this
  id = "mail"
}

resource "truenas_mail" "this" {
  outgoingserver = ""
  port           = 25
  security       = "PLAIN"
  smtp           = false
  user           = ""
}

import {
  to = truenas_alert_policy.this
  id = "alert_policy"
}

resource "truenas_alert_policy" "this" {
  classes = jsonencode({})
}

import {
  to = truenas_alert_service.snmp_trap
  id = "1"
}

resource "truenas_alert_service" "snmp_trap" {
  name    = "SNMP Trap"
  level   = "WARNING"
  enabled = true
  attributes = jsonencode({
    type            = "SNMPTrap"
    host            = "localhost"
    port            = 162
    v3              = false
    community       = var.snmp_community
    v3_username     = null
    v3_authkey      = null
    v3_privkey      = null
    v3_authprotocol = null
    v3_privprotocol = null
  })

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = truenas_alert_service.email
  id = "2"
}

resource "truenas_alert_service" "email" {
  name    = "E-Mail"
  level   = "WARNING"
  enabled = true
  attributes = jsonencode({
    type  = "Mail"
    email = ""
  })

  lifecycle {
    prevent_destroy = true
  }
}

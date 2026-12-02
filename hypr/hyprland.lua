require("appearance")
require("bindings")
require("rules")

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
-- No screen is attached to HDMI-A-1: the kernel forces it on for Sunshine
-- (nix/hosts/scylla/desktop.nix), and sunshine-display lights it only for a
-- stream or while no monitor is on.
hl.monitor({ output = "HDMI-A-1", disabled = true })

-- UWSM starts the Quickshell, network and polkit systemd services, plus XDG
-- autostart applications (including the existing Vicinae server).

local mod = "SUPER"
local wm = "SUPER + ALT"

hl.bind(mod .. " + SHIFT + Return", hl.dsp.exec_cmd("uwsm app -- ghostty"))
hl.bind(mod .. " + SHIFT + F", hl.dsp.exec_cmd("uwsm app -- dolphin"))
hl.bind(mod .. " + SHIFT + M", hl.dsp.exec_cmd("uwsm app -- spotify"))
hl.bind(mod .. " + SHIFT + B", hl.dsp.exec_cmd("uwsm app -- helium.desktop"))
-- Hex's GlobalShortcuts portal gives the app press and release. Driving its CLI
-- commands instead lost the release: a stop that arrived before the start was
-- dropped, leaving the recording pill up until another stop. The bind name is
-- the portal app id plus "dictation-" and the `dictation_hotkey` setting, so
-- keep that at option+space (programs.hex.shortcut).
hl.bind("ALT + Space", hl.dsp.global("anomaly.hex:dictation-ALT-space"))
-- Cancels a recording. Hyprland holds it for every app, so it has to be a
-- chord nothing else uses.
hl.bind("ALT + Escape", hl.dsp.global("anomaly.hex:cancel-dictation"))
hl.bind("CTRL + Space", hl.dsp.exec_cmd("vicinae toggle"))
-- Hyprland's sided mod-only release binds trigger on the trailing key, so bind
-- both orders to match Raycast's Option+Command (X+C) emoji search either way.
hl.bind("ALT_L + CTRL_L", hl.dsp.exec_cmd("vicinae deeplink 'vicinae://launch/core/search-emojis?toggle=true'"), { release = true })
hl.bind("CTRL_L + ALT_L", hl.dsp.exec_cmd("vicinae deeplink 'vicinae://launch/core/search-emojis?toggle=true'"), { release = true })
hl.bind(mod .. " + W", hl.dsp.window.close())
hl.bind(wm .. " + Space", hl.dsp.window.float({ action = "toggle" }))
hl.bind(wm .. " + F", hl.dsp.window.fullscreen())
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("hyprctl reload"))
hl.bind(mod .. " + CTRL + R", hl.dsp.exec_cmd("systemctl --user restart quickshell.service"))
hl.bind(mod .. " + SHIFT + Escape", hl.dsp.exit())

hl.bind(mod .. " + SHIFT + left", hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + SHIFT + right", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(wm .. " + Tab", hl.dsp.focus({ workspace = "previous" }))
hl.bind(wm .. " + H", hl.dsp.layout("focus l"))
hl.bind(wm .. " + L", hl.dsp.layout("focus r"))
hl.bind(wm .. " + K", hl.dsp.focus({ direction = "up" }))
hl.bind(wm .. " + J", hl.dsp.focus({ direction = "down" }))
hl.bind(wm .. " + left", hl.dsp.layout("focus l"))
hl.bind(wm .. " + right", hl.dsp.layout("focus r"))
hl.bind(wm .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(wm .. " + down", hl.dsp.focus({ direction = "down" }))
hl.bind(mod .. " + mouse_up", hl.dsp.window.cycle_next({ next = false }))
hl.bind(mod .. " + mouse_down", hl.dsp.window.cycle_next())
hl.bind(wm .. " + SHIFT + H", hl.dsp.layout("swapcol l"))
hl.bind(wm .. " + SHIFT + L", hl.dsp.layout("swapcol r"))
hl.bind(wm .. " + SHIFT + left", hl.dsp.layout("swapcol l"))
hl.bind(wm .. " + SHIFT + right", hl.dsp.layout("swapcol r"))
hl.bind(mod .. " + C", hl.dsp.layout("center"))
hl.bind(wm .. " + bracketright", hl.dsp.layout("colresize +conf"))
hl.bind(wm .. " + bracketleft", hl.dsp.layout("colresize -conf"))
hl.bind(mod .. " + comma", hl.dsp.layout("consume"))
hl.bind(mod .. " + period", hl.dsp.layout("expel"))

for workspace = 1, 10 do
    local key = workspace % 10
    hl.bind(mod .. " + " .. key, hl.dsp.focus({ workspace = workspace }))
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace }))
end

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"))
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"))
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"))
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"))
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"))
hl.bind("Print", hl.dsp.exec_cmd("uwsm app -- hypr-screenshot"))

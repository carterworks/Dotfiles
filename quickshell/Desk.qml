pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

Singleton {
    id: desk
    readonly property var favorites: ["helium", "com.mitchellh.ghostty", "org.kde.dolphin", "com.t3tools.T3Code", "spotify", "discord", "md.obsidian.Obsidian", "steam"]
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property int volume: Math.round((sink?.audio?.volume ?? 0) * 100)
    readonly property var player: Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null
    readonly property alias now: clock.date
    // Qt only counts to 12 when the format also prints AM or PM.
    readonly property string time: Qt.formatDateTime(now, "h:mm AP").split(" ")[0]

    SystemClock { id: clock; precision: SystemClock.Minutes }
    PwObjectTracker { objects: desk.sink ? [desk.sink] : [] }

    // Events arrive without geometry, so strip order needs a refresh after each.
    Connections {
        target: Hyprland
        // Not restart(): a steady stream of events would postpone the refresh forever.
        function onRawEvent(event) { settle.start(); }
    }
    Timer {
        id: settle
        interval: 30
        onTriggered: Hyprland.refreshToplevels()
    }
    // Swapping or resizing columns sends no event at all.
    Timer {
        interval: 500
        repeat: true
        running: true
        onTriggered: Hyprland.refreshToplevels()
    }
    Component.onCompleted: Hyprland.refreshToplevels()

    function left(window: var): real { return window.lastIpcObject.at?.[0] ?? 0; }
    function top(window: var): real { return window.lastIpcObject.at?.[1] ?? 0; }
    function rise(window: var): real { return window.lastIpcObject.size?.[1] ?? 1; }
    function span(window: var): real { return window.lastIpcObject.size?.[0] ?? 1; }

    // A window has no place in the order until its geometry arrives.
    function windowsIn(spaceId: int): var {
        return Hyprland.toplevels.values
            .filter(w => w.workspace?.id === spaceId && w.lastIpcObject.at)
            .sort((a, b) => left(a) - left(b) || top(a) - top(b));
    }

    // Kept here because the list is rebuilt whenever the space changes.
    property var openFolders: []
    function toggleFolder(spaceId: int): void {
        openFolders = openFolders.includes(spaceId) ? openFolders.filter(id => id !== spaceId) : [...openFolders, spaceId];
    }

    // Hyprland's own flag stays false until the first focus change after startup.
    function isActive(window: var): bool { return window?.wayland?.activated ?? false; }

    function appId(window: var): string { return window.wayland?.appId || window.lastIpcObject.class || ""; }
    // The lookup is a plain call, so read the list to re-run once it has loaded.
    function entryFor(id: string): var { return DesktopEntries.applications.values.length ? DesktopEntries.heuristicLookup(id) : null; }
    function iconFor(id: string): string { return Quickshell.iconPath(entryFor(id)?.icon || id, "application-x-executable"); }
    function appName(window: var): string { return entryFor(appId(window))?.name || appId(window); }

    function windowAt(address: string): var { return Hyprland.toplevels.values.find(w => w.address === address) ?? null; }

    function windowOf(id: string): var {
        const entry = entryFor(id);
        if (!entry) return null;
        const windows = Hyprland.toplevels.values.filter(w => w.workspace && entryFor(appId(w)) === entry);
        return windows.find(isActive) ?? windows.find(w => w.workspace === Hyprland.focusedWorkspace) ?? windows[0] ?? null;
    }

    function openFavorite(id: string): void {
        const running = windowOf(id);
        if (running) focus(running);
        else launch(["uwsm", "app", "--", id + ".desktop"]);
    }

    function focus(window: var): void { window?.wayland?.activate(); }
    function close(window: var): void { window?.wayland?.close(); }
    function launch(command: var): void { Quickshell.execDetached(command); }
    function omnibar(): void { launch(["vicinae", "toggle"]); }
    function goTo(spaceId: int): void { Hyprland.dispatch("hl.dsp.focus({ workspace = " + spaceId + " })"); }
    function toggleMute(): void { if (sink?.audio) sink.audio.muted = !sink.audio.muted; }
    function nudgeVolume(up: bool): void {
        if (!sink?.audio) return;
        if (up) sink.audio.muted = false;
        sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + (up ? 0.05 : -0.05)));
    }
}

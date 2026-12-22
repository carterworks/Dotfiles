pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "sun.js" as Sun

// Dark between sunset and sunrise. A manual choice holds until the sun next
// crosses the horizon, so it never has to be undone by hand.
Singleton {
    id: daylight
    // Denver, as the time zone names it. This repository is public, so keep it no more precise than a city.
    readonly property real latitude: 39.74
    readonly property real longitude: -104.98

    readonly property var schedule: Sun.schedule(Desk.now, latitude, longitude)
    readonly property bool manual: saved.until > Desk.now.getTime()
    readonly property bool dark: manual ? saved.dark : schedule.dark
    readonly property string summary: {
        const next = (schedule.dark ? "sunrise, " : "sunset, ") + Qt.formatDateTime(new Date(schedule.next), "h:mm AP");
        return (dark ? "Dark" : "Light") + (manual ? " by hand until " : ", following the sun until ") + next;
    }

    function toggle(): void {
        const wanted = !dark;
        saved.until = wanted === schedule.dark ? 0 : schedule.next;
        saved.dark = wanted;
        // Once, after both changes: saving on each reloads the half-written pair.
        file.writeAdapter();
    }

    // Browsers, GTK and Electron apps follow this through the settings portal.
    function publish(): void {
        Quickshell.execDetached(["dconf", "write", "/org/gnome/desktop/interface/color-scheme", dark ? "'prefer-dark'" : "'prefer-light'"]);
    }
    property bool ready: false
    onDarkChanged: if (ready) publish()
    // Only the real shell calls this. A preview has its own saved state, so it
    // would publish a mode the user did not choose.
    function lead(): void {
        ready = true;
        publish();
    }
    // The saved choice loads in the background; wait, or the wrong mode shows first.
    Component.onCompleted: file.waitForJob()

    FileView {
        id: file
        path: Quickshell.statePath("daylight.json")
        printErrors: false
        JsonAdapter {
            id: saved
            property bool dark: false
            property double until: 0
        }
    }
}

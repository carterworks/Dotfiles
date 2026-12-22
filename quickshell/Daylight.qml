pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "sun.js" as Sun

Singleton {
    id: daylight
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
        file.writeAdapter();
    }

    function publish(): void {
        Quickshell.execDetached(["dconf", "write", "/org/gnome/desktop/interface/color-scheme", dark ? "'prefer-dark'" : "'prefer-light'"]);
    }
    property bool ready: false
    onDarkChanged: if (ready) publish()
    function lead(): void {
        ready = true;
        publish();
    }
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

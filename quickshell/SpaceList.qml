pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

// Windows, the new-window row, the folders and what is in them share one list so
// that opening or closing any of them slides everything below it together.
ListView {
    id: list
    required property int spaceId
    readonly property var folders: Hyprland.workspaces.values
        .map(w => w.id)
        .filter(id => id > 0 && id !== spaceId && Desk.windowsIn(id).length > 0)
        .sort((a, b) => a - b)
    clip: true
    spacing: 3
    boundsBehavior: Flickable.StopAtBounds

    // Rows are strings, not objects: ScriptModel (0.3.2) replaces new-but-equal
    // objects by position, which animates the last row whatever really changed.
    model: ScriptModel {
        values: [
            ...Desk.windowsIn(list.spaceId).map(w => "window:" + w.address),
            "new",
            ...(list.folders.length ? ["divider"] : []),
            ...[].concat(...list.folders.map(id => [
                "folder:" + id,
                ...(Desk.openFolders.includes(id) ? Desk.windowsIn(id).map(w => "inside:" + w.address) : [])
            ]))
        ]
    }

    delegate: Loader {
        id: slot
        required property string modelData
        readonly property string kind: modelData.split(":")[0]
        readonly property string target: modelData.split(":")[1] ?? ""
        width: ListView.view.width
        height: kind === "divider" ? 17 : 38
        sourceComponent: ({ window: windowRow, inside: insideRow, new: newRow, divider: divider, folder: folder })[kind]
        Component { id: windowRow; WindowRow { window: Desk.windowAt(slot.target) } }
        Component { id: insideRow; WindowRow { window: Desk.windowAt(slot.target); inset: 16 } }
        Component { id: folder; SpaceFolder { spaceId: parseInt(slot.target) } }
        Component {
            id: divider
            Item { Rectangle { anchors.centerIn: parent; width: parent.width - 8; height: 1; color: Nord.fade(Nord.muted, 0.18) } }
        }
        Component {
            id: newRow
            Pressable {
                label: "Open an app"
                onActivated: Desk.omnibar()
                RowLayout {
                    anchors { fill: parent; leftMargin: 11 }
                    spacing: 11
                    Glyph { name: "plus"; color: Nord.muted }
                    Label { text: "New window"; color: Nord.muted; Layout.fillWidth: true }
                }
            }
        }
    }

    add: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.enter; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }
        NumberAnimation { property: "scale"; from: Motion.reduced ? 1 : 0.95; to: 1; duration: Motion.enter; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } }
    }
    remove: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Motion.exit; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }
        NumberAnimation { property: "scale"; to: Motion.reduced ? 1 : 0.97; duration: Motion.exit; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } }
    }
    addDisplaced: Transition { Settle {} }
    removeDisplaced: Transition { Settle {} }
    // Reordering is a keyboard action, so it lands at once.
    move: Transition { PropertyAction { properties: "opacity,scale"; value: 1 } }
    moveDisplaced: Transition { PropertyAction { properties: "opacity,scale"; value: 1 } }

    // The entering row's own curve, so the gap is open before the row shows.
    component Settle: ParallelAnimation {
        NumberAnimation { property: "y"; duration: Motion.reduced ? 0 : Motion.enter; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } }
        // A row caught mid-entrance would otherwise stay half faded.
        NumberAnimation { properties: "opacity,scale"; to: 1; duration: Motion.exit }
    }
}

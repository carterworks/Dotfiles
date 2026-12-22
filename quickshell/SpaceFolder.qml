import QtQuick
import QtQuick.Layouts

// Another occupied space. Closed, it shows the apps inside; open, its windows
// follow it in the list.
Pressable {
    id: folder
    required property int spaceId
    readonly property var space: Spaces.of(spaceId)
    readonly property bool open: Desk.openFolders.includes(spaceId)
    label: (open ? "Fold " : "Unfold ") + space.name
    onActivated: Desk.toggleFolder(spaceId)

    RowLayout {
        anchors { fill: parent; leftMargin: 8; rightMargin: 5 }
        spacing: 9
        Rectangle {
            implicitWidth: 22
            implicitHeight: 22
            radius: 7
            color: Nord.mix(Nord.snow, folder.space.tint, 0.65)
            Glyph { anchors.centerIn: parent; name: folder.space.icon; color: Nord.polar; size: 13 }
        }
        Label { text: folder.space.name; Layout.fillWidth: true; font.weight: folder.open ? Font.Medium : Font.Normal }
        Item {
            readonly property bool offered: folder.hovered || visit.hovered
            implicitWidth: Math.max(apps.width + 5, visit.width)
            implicitHeight: visit.height
            Row {
                id: apps
                anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                spacing: 5
                opacity: folder.open || parent.offered ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.hover; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } } }
                Repeater {
                    model: Desk.windowsIn(folder.spaceId).slice(0, 4)
                    AppIcon { required property var modelData; app: Desk.appId(modelData); implicitSize: 16 }
                }
            }
            GlyphButton {
                id: visit
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                icon: "arrow-right"
                label: "Go to " + folder.space.name
                glyphSize: 14
                implicitWidth: 26
                implicitHeight: 26
                radius: 7
                hover: Nord.sunken
                visible: parent.offered
                onActivated: Desk.goTo(folder.spaceId)
            }
        }
    }
}

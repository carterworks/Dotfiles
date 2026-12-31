import QtQuick
import QtQuick.Layouts

Pressable {
    id: box
    label: "Open Switchblade"
    implicitHeight: 40
    radius: 12
    rest: Nord.fade(Nord.raised, 0.6)
    hover: Nord.raised
    onActivated: Desk.omnibar()
    RowLayout {
        anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
        spacing: 9
        Glyph { name: "search"; color: Nord.muted; size: 15 }
        Label { text: "Search or run…"; color: Nord.muted; Layout.fillWidth: true }
        Rectangle {
            implicitWidth: keys.implicitWidth + 12
            implicitHeight: 22
            radius: 6
            color: Nord.fade(Nord.sunken, 0.8)
            Label { id: keys; anchors.centerIn: parent; text: "Ctrl Space"; font.pixelSize: 10; font.weight: Font.Medium; color: Nord.muted }
        }
    }
}

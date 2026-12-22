import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets

Rectangle {
    id: card
    readonly property var player: Desk.player
    property color tint: Nord.ice
    visible: player !== null
    implicitHeight: 60
    radius: 14
    color: Nord.fade(Nord.raised, 0.6)

    Timer {
        running: card.player?.isPlaying ?? false
        interval: 1000
        repeat: true
        onTriggered: card.player.positionChanged()
    }

    RowLayout {
        anchors { fill: parent; margins: 8 }
        spacing: 10
        ClippingRectangle {
            implicitWidth: 44
            implicitHeight: 44
            radius: 9
            color: Nord.mix(Nord.sunken, card.tint, 0.5)
            Glyph { anchors.centerIn: parent; name: "music"; color: Nord.text; size: 18 }
            Image { anchors.fill: parent; source: card.player?.trackArtUrl ?? ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(88, 88) }
        }
        ColumnLayout {
            spacing: 1
            Layout.fillWidth: true
            Label { text: card.player?.trackTitle || "Nothing playing"; font.weight: Font.DemiBold; font.pixelSize: 12; Layout.fillWidth: true }
            Label { text: card.player?.trackArtist || card.player?.identity || ""; font.pixelSize: 11; color: Nord.muted; Layout.fillWidth: true }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 4
                implicitHeight: 3
                radius: 2
                color: Nord.sunken
                Rectangle {
                    height: parent.height
                    radius: 2
                    color: Nord.mix(card.tint, Nord.ink, 0.25)
                    width: parent.width * Math.min(1, card.player?.length > 0 ? card.player.position / card.player.length : 0)
                }
            }
        }
        GlyphButton { icon: card.player?.isPlaying ? "pause" : "play"; label: "Play or pause"; ink: Nord.text; enabled: card.player?.canTogglePlaying ?? false; opacity: enabled ? 1 : 0.4; onActivated: card.player.togglePlaying() }
        GlyphButton { icon: "skip-forward"; label: "Next track"; ink: Nord.text; enabled: card.player?.canGoNext ?? false; opacity: enabled ? 1 : 0.4; Layout.leftMargin: -8; onActivated: card.player.next() }
    }
}

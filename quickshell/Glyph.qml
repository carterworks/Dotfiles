import QtQuick
import QtQuick.Effects

Item {
    id: glyph
    property string name
    property color color: Nord.text
    property int size: 16
    implicitWidth: size
    implicitHeight: size

    Image {
        id: source
        anchors.fill: parent
        source: Qt.resolvedUrl("icons/" + glyph.name + ".svg")
        sourceSize: Qt.size(glyph.size * 2, glyph.size * 2)
        visible: false
    }
    // Lucide strokes are black, which colorization alone would leave black.
    MultiEffect {
        anchors.fill: parent
        source: source
        brightness: 1
        colorization: 1
        colorizationColor: glyph.color
    }
}

import QtQuick

Pressable {
    id: button
    property string icon
    property color ink: Nord.muted
    property int glyphSize: 16
    implicitWidth: 30
    implicitHeight: 30
    tip: label
    Glyph { id: glyph; anchors.centerIn: parent; color: button.ink; size: button.glyphSize; name: button.icon }

    // A click that swaps the icon settles in; the same change from a media key is instant.
    property real clickedAt: 0
    onActivated: clickedAt = Date.now()
    onIconChanged: if (Date.now() - clickedAt < 500) swap.restart()
    ParallelAnimation {
        id: swap
        NumberAnimation { target: glyph; property: "opacity"; from: 0; to: 1; duration: Motion.press; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }
        NumberAnimation { target: glyph; property: "scale"; from: Motion.reduced ? 1 : 0.9; to: 1; duration: Motion.press; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } }
    }
}

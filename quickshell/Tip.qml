import QtQuick
import QtQuick.Controls as Controls

Controls.ToolTip {
    id: tip
    readonly property bool below: parent && parent.mapToItem(null, 0, 0).y < 200
    delay: 400
    margins: 6
    padding: 8
    y: below ? parent.height + 6 : -height - 6
    transformOrigin: below ? Controls.Popup.Top : Controls.Popup.Bottom
    implicitWidth: Math.min(implicitContentWidth + leftPadding + rightPadding, 230)
    contentItem: Label { text: tip.text; font.pixelSize: 12; wrapMode: Text.Wrap }
    background: Rectangle { radius: 8; color: Nord.surface; border { width: 1; color: Nord.line } }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 125; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }
        NumberAnimation { property: "scale"; from: Motion.reduced ? 1 : 0.97; to: 1; duration: 125; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } }
    }
    exit: null
}

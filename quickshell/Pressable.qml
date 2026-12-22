import QtQuick

Rectangle {
    id: pressable
    signal activated()
    signal dismissed()
    signal menuRequested()
    signal scrolled(int delta)
    property bool raised: false
    property color rest: "transparent"
    property color hover: Nord.fade(Nord.raised, 0.45)
    readonly property alias hovered: mouse.containsMouse
    property string label
    property string tip
    radius: 10
    // Selection follows the keyboard, so it changes at once; only the hover layer fades.
    color: raised ? Nord.raised : rest
    scale: mouse.pressed && !Motion.reduced ? 0.97 : 1
    Accessible.role: Accessible.Button
    Accessible.name: label
    Behavior on scale { NumberAnimation { duration: Motion.press; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutQuad } } }

    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: pressable.hover
        opacity: mouse.containsMouse && !pressable.raised ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.hover; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } } }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: event => {
            if (event.button === Qt.MiddleButton) pressable.dismissed();
            else if (event.button === Qt.RightButton) pressable.menuRequested();
            else pressable.activated();
        }
        onWheel: event => {
            event.accepted = pressable.scrolls;
            if (pressable.scrolls && event.angleDelta.y !== 0) pressable.scrolled(event.angleDelta.y);
        }
    }
    // Otherwise the wheel belongs to the list underneath.
    property bool scrolls: false

    Loader {
        active: pressable.tip !== "" && mouse.containsMouse
        anchors.fill: parent
        sourceComponent: Item { Tip { text: pressable.tip; visible: !mouse.pressed } }
    }
}

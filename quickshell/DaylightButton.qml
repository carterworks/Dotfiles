import QtQuick

// A day wheel: the sun rolls out of the window as the moon rolls in.
// With reduced motion they dissolve into each other in place.
Pressable {
    id: button
    label: Daylight.dark ? "Switch to light" : "Switch to dark"
    tip: Daylight.summary
    implicitWidth: 30
    implicitHeight: 30
    onActivated: Daylight.toggle()

    component Dissolve: NumberAnimation { duration: Motion.enter; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }

    Item {
        anchors.centerIn: parent
        width: 18
        height: 18
        clip: true
        Item {
            width: 18
            height: 18
            transform: Rotation {
                origin { x: 9; y: 24 }
                angle: Daylight.dark && !Motion.reduced ? 180 : 0
                Behavior on angle {
                    enabled: !Motion.reduced
                    NumberAnimation { duration: Motion.mode; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeInOutCubic } }
                }
            }
            Glyph { x: 1; y: 1; name: "sun"; color: Nord.ink; opacity: Motion.reduced && Daylight.dark ? 0 : 1; Behavior on opacity { Dissolve {} } }
            Glyph { x: 1; y: Motion.reduced ? 1 : 31; rotation: Motion.reduced ? 0 : 180; name: "moon"; color: Nord.ink; opacity: Motion.reduced && !Daylight.dark ? 0 : 1; Behavior on opacity { Dissolve {} } }
        }
    }
}

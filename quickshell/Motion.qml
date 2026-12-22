pragma Singleton
import QtQuick

// Durations and curves shared with hypr/appearance.lua, so a window and its row move as one.
// Whatever a keyboard shortcut drives (switching space, moving focus) is not animated at all.
QtObject {
    readonly property bool reduced: Application.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property int enter: 180
    readonly property int exit: 120
    readonly property int press: 150
    readonly property int hover: 100
    readonly property int mode: 300

    readonly property var easeOutExpo: [0.19, 1, 0.22, 1, 1, 1]
    readonly property var easeOutQuad: [0.25, 0.46, 0.45, 0.94, 1, 1]
    readonly property var easeInOutCubic: [0.645, 0.045, 0.355, 1, 1, 1]
    readonly property var ease: [0.25, 0.1, 0.25, 1, 1, 1]
}

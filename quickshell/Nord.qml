pragma Singleton
import QtQuick

QtObject {
    id: nord
    readonly property bool dark: Daylight.dark

    // Text crosses quickly at the midpoint; fading it alongside the sheet would
    // make both the same grey halfway through.
    component Cross: SequentialAnimation {
        PauseAnimation { duration: Motion.mode * 0.3 }
        ColorAnimation { duration: Motion.mode * 0.2 }
    }
    component Fade: ColorAnimation { duration: Motion.mode; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } }

    // Snow Storm by day, Polar Night after sunset.
    property color base: dark ? "#2e3440" : "#e5e9f0"
    property color surface: dark ? "#3b4252" : "#eceff4"
    property color sunken: dark ? "#434c5e" : "#d8dee9"
    property color raised: dark ? "#4c566a" : "#f8f9fb"
    property color line: dark ? "#434c5e" : "#cbd3df"
    property color ink: dark ? "#eceff4" : "#2e3440"
    property color text: dark ? "#e5e9f0" : "#3b4252"
    property color accent: dark ? "#88c0d0" : "#5e81ac"
    property color muted: dark ? "#c3cad7" : "#4c566a"
    // A tint reads far stronger on a dark sheet than on a light one.
    property real washStrength: dark ? 0.45 : 1
    Behavior on base { Fade {} }
    Behavior on surface { Fade {} }
    Behavior on sunken { Fade {} }
    Behavior on raised { Fade {} }
    Behavior on line { Fade {} }
    Behavior on accent { Fade {} }
    Behavior on ink { Cross {} }
    Behavior on text { Cross {} }
    Behavior on muted { Cross {} }
    Behavior on washStrength { NumberAnimation { duration: Motion.mode; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } } }

    readonly property color polar: "#2e3440"
    readonly property color snow: "#e5e9f0"
    readonly property color teal: "#8fbcbb"
    readonly property color ice: "#88c0d0"
    readonly property color blue: "#81a1c1"
    readonly property color deep: "#5e81ac"
    readonly property color orange: "#d08770"
    readonly property color yellow: "#ebcb8b"
    readonly property color green: "#a3be8c"
    readonly property color purple: "#b48ead"

    readonly property string font: "Inter"

    function mix(from: color, to: color, amount: real): color {
        return Qt.rgba(from.r + (to.r - from.r) * amount, from.g + (to.g - from.g) * amount, from.b + (to.b - from.b) * amount, 1);
    }
    function wash(tint: color, amount: real): color { return mix(base, tint, amount * washStrength); }
    function fade(base: color, alpha: real): color { return Qt.rgba(base.r, base.g, base.b, alpha); }
}

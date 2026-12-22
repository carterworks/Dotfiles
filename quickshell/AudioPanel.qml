pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Wayland

// Sidebar audio popover.
//
// Anchored to the sidebar speaker: the card's top edge lines up with the
// button and it overlaps the sidebar slightly, then scales out of that
// top-left corner. A fullscreen transparent surface sits underneath purely to
// catch outside clicks; every visible surface is opaque.
//
// It covers the common cases: choosing the default output/input, per-device
// and per-application volume and mute. Port and profile selection are
// deliberately out of scope because Quickshell's PipeWire service does not
// expose them; use wpctl for those.
PanelWindow {
    id: panel
    property bool open: false
    // The speaker button's left and bottom edges; the popover hangs from them
    // like a dropdown.
    property real anchorLeft: 14
    property real anchorBottom: 42
    property int anchorGap: 4
    // Kept mapped through the exit transition, then unmapped.
    property bool closing: false

    readonly property var sinks: Pipewire.nodes.values.filter(n => !n.isStream && n.isSink && n.audio)
    readonly property var sources: Pipewire.nodes.values.filter(n => !n.isStream && !n.isSink && n.audio)
    readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.audio)

    visible: open || closing
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "miasma-audio"
    WlrLayershell.layer: WlrLayer.Overlay
    // Only grabs the keyboard while the user is interacting with the panel,
    // which lets Escape close it without stealing focus otherwise.
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    color: "transparent"

    onOpenChanged: {
        if (open)
            closing = false;
        else if (visible)
            closing = true;
    }

    Timer {
        interval: Motion.exit + 20
        running: panel.closing
        onTriggered: panel.closing = false
    }

    function toggle(button: Item, on: var): void {
        const here = open && screen === on;
        if (!here) {
            const at = button.mapToItem(null, 0, button.height);
            anchorLeft = at.x;
            anchorBottom = at.y;
            screen = on;
        }
        open = !here;
    }

    function makeDefault(node) {
        if (node.isStream) return;
        if (node.isSink) Pipewire.preferredDefaultAudioSink = node;
        else Pipewire.preferredDefaultAudioSource = node;
    }

    // Keep properties flowing for every node on screen.
    PwObjectTracker { objects: [...panel.sinks, ...panel.sources, ...panel.streams] }

    Shortcut {
        sequence: "Escape"
        enabled: panel.open
        onActivated: panel.open = false
    }

    MouseArea {
        anchors.fill: parent
        onClicked: panel.open = false
    }

    Rectangle {
        id: card
        anchors.left: parent.left
        anchors.top: parent.top
        // Flush with the button's left edge and a short step below it.
        anchors.leftMargin: panel.anchorLeft
        anchors.topMargin: panel.anchorBottom + panel.anchorGap
        width: 320
        height: Math.min(content.implicitHeight + 24, 460)
        radius: 12
        color: Nord.surface
        border { width: 1; color: Nord.line }
        clip: true

        // Grow out of the corner nearest the speaker, never from the center,
        // and never from zero.
        transformOrigin: Item.TopLeft
        opacity: panel.open ? 1 : 0
        scale: panel.open || Motion.reduced ? 1 : 0.96
        Behavior on opacity { NumberAnimation { duration: panel.open ? Motion.enter : Motion.exit; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } } }
        Behavior on scale { NumberAnimation { duration: panel.open ? Motion.enter : Motion.exit; easing { type: Easing.BezierSpline; bezierCurve: Motion.easeOutExpo } } }

        // Swallow clicks so hitting the card does not dismiss the popover.
        MouseArea { anchors.fill: parent }

        Controls.ScrollView {
            id: scroller
            anchors { fill: parent; margins: 12 }
            contentWidth: availableWidth
            clip: true
            Controls.ScrollBar.vertical.policy: Controls.ScrollBar.AsNeeded

            ColumnLayout {
                id: content
                width: scroller.availableWidth
                spacing: 2

                component SectionLabel: Label {
                    color: Nord.muted
                    font.pixelSize: 11
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    Layout.bottomMargin: 2
                }

                Label {
                    visible: panel.sinks.length + panel.sources.length + panel.streams.length === 0
                    text: "No audio devices found."
                    color: Nord.muted
                    font.pixelSize: 12
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                }

                SectionLabel { visible: panel.sinks.length > 0; text: "Output" }
                Repeater {
                    model: panel.sinks
                    AudioRow {
                        required property var modelData
                        Layout.fillWidth: true
                        node: modelData
                        selectable: true
                        selected: modelData.id === Pipewire.defaultAudioSink?.id
                        onActivated: panel.makeDefault(modelData)
                    }
                }

                SectionLabel { visible: panel.sources.length > 0; text: "Input" }
                Repeater {
                    model: panel.sources
                    AudioRow {
                        required property var modelData
                        Layout.fillWidth: true
                        node: modelData
                        selectable: true
                        selected: modelData.id === Pipewire.defaultAudioSource?.id
                        onActivated: panel.makeDefault(modelData)
                    }
                }

                SectionLabel { visible: panel.streams.length > 0; text: "Applications" }
                Repeater {
                    model: panel.streams
                    AudioRow {
                        required property var modelData
                        Layout.fillWidth: true
                        node: modelData
                    }
                }
            }
        }
    }
}

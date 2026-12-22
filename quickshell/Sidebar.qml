pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: bar
    required property int spaceId
    required property var notificationServer
    required property var audioPanel
    readonly property var space: Spaces.of(spaceId)
    readonly property color tint: space.tint
    readonly property var notifications: notificationServer.trackedNotifications.values.filter(n => !n.transient)
    property bool showNotifications: false

    anchors { top: true; bottom: true; left: true }
    implicitWidth: 268
    exclusiveZone: implicitWidth
    color: "transparent"
    WlrLayershell.namespace: "miasma-sidebar"

    // Opaque, because columns scrolled off to the left pass under the bar.
    Sheet { anchors.fill: parent; tint: bar.tint }

    ColumnLayout {
        anchors { fill: parent; margins: 12 }
        spacing: 12

        RowLayout {
            spacing: 0
            DaylightButton {}
            Label { Layout.leftMargin: 4; text: Desk.time; font.pixelSize: 15; font.weight: Font.DemiBold; color: Nord.ink }
            Label { text: Qt.formatDateTime(Desk.now, "ddd d MMM"); font.pixelSize: 12; color: Nord.muted; Layout.leftMargin: 8; Layout.fillWidth: true }
            GlyphButton {
                id: speaker
                icon: Desk.muted ? "volume-x" : "volume-2"
                label: Desk.muted ? "Muted" : "Volume " + Desk.volume + "%"
                raised: bar.audioPanel.open
                scrolls: true
                onActivated: bar.audioPanel.toggle(speaker, bar.screen)
                onDismissed: Desk.toggleMute()
                onScrolled: delta => Desk.nudgeVolume(delta > 0)
            }
            GlyphButton { icon: "clipboard-list"; label: "Clipboard history"; onActivated: Desk.launch(["vicinae", "deeplink", "vicinae://launch/clipboard/history"]) }
        }

        Omnibox { Layout.fillWidth: true }

        GridLayout {
            columns: 4
            rowSpacing: 6
            columnSpacing: 6
            Layout.fillWidth: true
            Repeater {
                model: Desk.favorites
                Pressable {
                    id: favorite
                    required property string modelData
                    readonly property var running: Desk.windowOf(modelData)
                    label: Desk.entryFor(modelData)?.name ?? modelData
                    tip: label
                    raised: Desk.isActive(running)
                    rest: Nord.fade(Nord.raised, 0.4)
                    hover: Nord.fade(Nord.raised, 0.75)
                    radius: 12
                    Layout.fillWidth: true
                    implicitHeight: 48
                    onActivated: Desk.openFavorite(modelData)
                    AppIcon { anchors.centerIn: parent; app: favorite.modelData; implicitSize: 22 }
                    Rectangle {
                        opacity: favorite.running ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.enter; easing { type: Easing.BezierSpline; bezierCurve: Motion.ease } } }
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 4 }
                        width: 4; height: 4; radius: 2
                        color: Nord.muted
                    }
                }
            }
        }

        RowLayout {
            Layout.leftMargin: 6
            Layout.topMargin: 6
            spacing: 2
            Glyph { visible: bar.showNotifications; name: "bell"; color: Nord.muted; size: 15 }
            Label { text: bar.showNotifications ? "Notifications" : bar.space.name; font.weight: Font.DemiBold; Layout.leftMargin: bar.showNotifications ? 6 : 0; Layout.fillWidth: true }
            GlyphButton {
                visible: bar.showNotifications && bar.notifications.length > 0
                icon: "x"
                label: "Clear all"
                implicitHeight: 26
                onActivated: bar.notifications.slice().forEach(n => n.dismiss())
            }
            GlyphButton {
                icon: "bell"
                label: bar.notifications.length ? "Notifications (" + bar.notifications.length + ")" : "No notifications"
                raised: bar.showNotifications
                implicitHeight: 26
                onActivated: bar.showNotifications = !bar.showNotifications
                Rectangle {
                    visible: bar.notifications.length > 0
                    anchors { top: parent.top; right: parent.right; topMargin: 4; rightMargin: 6 }
                    width: 6; height: 6; radius: 3
                    color: Nord.accent
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: -4
            // Rebuilt per space: a switch is instant, and only real opens and closes animate.
            Repeater {
                model: bar.showNotifications ? [] : [bar.spaceId]
                SpaceList {
                    required property int modelData
                    spaceId: modelData
                    anchors.fill: parent
                }
            }
            ListView {
                visible: bar.showNotifications
                anchors.fill: parent
                clip: true
                spacing: 6
                boundsBehavior: Flickable.StopAtBounds
                // Keeps the scroll position when one arrives or goes.
                model: ScriptModel { values: bar.showNotifications ? bar.notifications : [] }
                delegate: NotificationCard {
                    required property var modelData
                    notification: modelData
                    width: ListView.view.width
                }
            }
            Label { visible: bar.showNotifications && bar.notifications.length === 0; text: "All caught up."; color: Nord.muted; x: 6; y: 8 }
        }

        NowPlaying { Layout.fillWidth: true; tint: bar.tint }

        Tray { window: bar; Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: parent.width }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 2
            Repeater {
                model: Spaces.count
                Pressable {
                    id: number
                    required property int index
                    readonly property int spaceId: index + 1
                    readonly property bool here: spaceId === bar.spaceId
                    label: Spaces.of(spaceId).name
                    raised: here
                    radius: 7
                    implicitWidth: 22
                    implicitHeight: 28
                    onActivated: Desk.goTo(spaceId)
                    Label {
                        anchors.centerIn: parent
                        text: number.spaceId
                        font.pixelSize: 12
                        font.weight: number.here ? Font.DemiBold : Font.Normal
                        color: number.here ? Nord.ink : Nord.muted
                    }
                    Rectangle {
                        visible: Desk.windowsIn(number.spaceId).length > 0
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                        width: 3; height: 3; radius: 1.5
                        color: Nord.muted
                    }
                }
            }
        }
    }
}

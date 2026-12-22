import QtQuick
import QtQuick.Layouts

Pressable {
    id: row
    required property var window
    property int inset: 0
    readonly property string liveTitle: window?.title ?? ""
    readonly property string liveApp: window ? Desk.appId(window) : ""
    // The window is gone before its row has faded out, so hold on to what it said.
    property string title
    property string app
    onLiveTitleChanged: if (window) title = liveTitle
    onLiveAppChanged: if (window) app = liveApp

    label: title
    tip: name.truncated ? title : ""
    raised: Desk.isActive(window)
    onActivated: Desk.focus(window)
    onDismissed: Desk.close(window)

    RowLayout {
        anchors { fill: parent; leftMargin: 10 + row.inset; rightMargin: 5 }
        spacing: 10
        AppIcon { app: row.app }
        Label { id: name; text: row.title; Layout.fillWidth: true; font.weight: row.raised ? Font.Medium : Font.Normal }
        GlyphButton {
            icon: "x"
            label: "Close window"
            tip: ""
            glyphSize: 13
            implicitWidth: 26
            implicitHeight: 26
            radius: 7
            hover: Nord.sunken
            visible: row.hovered || row.raised || hovered
            onActivated: Desk.close(row.window)
        }
    }
}

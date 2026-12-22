pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray

Flow {
    id: tray
    required property var window
    spacing: 2
    Repeater {
        model: SystemTray.items
        Pressable {
            id: item
            required property var modelData
            width: 30
            height: 30
            label: modelData.tooltipTitle || modelData.title
            tip: label
            scrolls: true
            onActivated: modelData.onlyMenu ? menu() : modelData.activate()
            onDismissed: modelData.secondaryActivate()
            onScrolled: delta => modelData.scroll(delta, false)
            onMenuRequested: menu()
            Image { anchors.centerIn: parent; width: 17; height: 17; source: item.modelData.icon; sourceSize: Qt.size(34, 34) }

            function menu(): void {
                const at = item.mapToItem(null, item.width, 0);
                modelData.display(tray.window, at.x, at.y);
            }
        }
    }
}

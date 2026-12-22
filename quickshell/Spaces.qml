pragma Singleton
import QtQuick

QtObject {
    readonly property int count: 10
    readonly property var tints: [Nord.ice, Nord.green, Nord.purple, Nord.orange]

    function of(id: int): var {
        return { name: "Space " + id, tint: tints[id - 1] ?? Nord.blue };
    }
}

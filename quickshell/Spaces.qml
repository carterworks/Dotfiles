pragma Singleton
import QtQuick

QtObject {
    readonly property var named: [
        { id: 1, name: "Build", icon: "code", tint: Nord.ice },
        { id: 2, name: "Home", icon: "house", tint: Nord.green },
        { id: 3, name: "Reading", icon: "book-open", tint: Nord.purple },
        { id: 4, name: "Play", icon: "gamepad-2", tint: Nord.orange }
    ]

    function of(id: int): var {
        return named.find(space => space.id === id) ?? { id: id, name: "Space " + id, icon: "layers", tint: Nord.blue };
    }
}

import QtQuick

Rectangle {
    id: sheet
    required property color tint
    gradient: Gradient {
        GradientStop { position: 0; color: Nord.wash(sheet.tint, 0.4) }
        GradientStop { position: 0.55; color: Nord.wash(sheet.tint, 0.28) }
        GradientStop { position: 1; color: Nord.wash(sheet.tint, 0.14) }
    }
}

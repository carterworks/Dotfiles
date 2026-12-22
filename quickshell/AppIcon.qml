import QtQuick
import Quickshell.Widgets

IconImage {
    property string app
    source: Desk.iconFor(app)
    implicitSize: 18
    mipmap: true
}

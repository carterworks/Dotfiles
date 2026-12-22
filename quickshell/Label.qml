import QtQuick

Text {
    // Titles come from web pages and media, so never let them be markup.
    textFormat: Text.PlainText
    color: Nord.text
    font.family: Nord.font
    font.pixelSize: 13
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}

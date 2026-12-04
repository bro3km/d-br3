import QtQuick

Text {
    property string icon
    property int size: 16
    text: icon
    color: LockTheme.fg
    font.family: LockTheme.iconFont
    font.pixelSize: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}

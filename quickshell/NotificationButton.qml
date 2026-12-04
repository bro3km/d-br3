import QtQuick
import QtQuick.Layouts

// Action button of a notification, same style as the phone buttons (PhoneActionButton.qml).
Rectangle {
    id: root

    property string label

    signal clicked()

    Layout.fillWidth: true
    implicitHeight: Theme.ps(32)
    radius: Theme.radius
    color: mouse.containsMouse ? Qt.lighter(Theme.card, 1.6) : Theme.card

    Text {
        anchors.centerIn: parent
        width: parent.width - Theme.ps(16)
        horizontalAlignment: Text.AlignHCenter
        text: root.label
        elide: Text.ElideRight
        color: Theme.foreground
        font.family: Theme.font
        font.pixelSize: Theme.ps(12)
        textFormat: Text.PlainText
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}

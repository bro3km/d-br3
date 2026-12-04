import QtQuick

// Entry of the phone menu (PhonePanel.qml), looks like a TrayMenu.qml row.
Rectangle {
    id: root

    // LineIcon name
    property string icon
    property string label
    property color textColor: Theme.foreground

    signal clicked()

    width: parent ? parent.width : 0
    height: Theme.ps(32)
    radius: 6
    color: mouse.containsMouse && enabled ? Theme.hover : "transparent"
    opacity: enabled ? 1 : 0.4

    LineIcon {
        x: Theme.ps(10)
        anchors.verticalCenter: parent.verticalCenter
        name: root.icon
        size: Theme.ps(14)
        color: root.textColor
    }
    PhoneText {
        x: Theme.ps(34)
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        color: root.textColor
        font.pixelSize: 11
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        onClicked: root.clicked()
    }
}

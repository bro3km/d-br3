import QtQuick

// Device card in the Bluetooth list of the quick settings (cards like in br3-dots):
// icon, name and status line; connected devices are filled with the accent colour.
Rectangle {
    id: root

    property string icon
    property int iconLevel: 0
    property real iconStrength: -1
    property string title
    property string subtitle
    property bool active: false
    property bool busy: false

    signal clicked
    signal rightClicked

    readonly property color fg: active ? Theme.accentFg : Theme.foreground

    width: parent ? parent.width : 0
    implicitHeight: Theme.ps(54)
    radius: Theme.radius
    color: active ? Theme.accent : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
    Behavior on color { ColorAnimation { duration: 150 } }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: m => m.button === Qt.RightButton ? root.rightClicked() : root.clicked()
    }

    LineIcon {
        id: icon
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: Theme.ps(16)
        width: Theme.ps(20)
        // No icon (e.g. VPN list): hide it and let the text start at the left padding
        visible: root.icon !== ""
        name: root.icon
        level: root.iconLevel
        strength: root.iconStrength
        color: root.active ? Theme.accentFg : Theme.dimmed
        size: Theme.ps(18)
    }

    Column {
        anchors.left: icon.visible ? icon.right : parent.left
        anchors.leftMargin: icon.visible ? Theme.ps(14) : Theme.ps(16)
        anchors.right: parent.right
        anchors.rightMargin: Theme.ps(16)
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Label {
            width: parent.width
            anchors.verticalCenter: undefined
            text: root.title
            // Names come from outside (SSIDs, devices, VPNs): never render them as rich text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.fg
            font.weight: root.active ? Font.Bold : Font.Normal
        }
        Label {
            width: parent.width
            anchors.verticalCenter: undefined
            visible: text !== ""
            text: root.subtitle
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.active ? Qt.rgba(0, 0, 0, 0.7) : Theme.dimmed
            font.pixelSize: 10
            opacity: root.busy ? 0.6 : 1
        }
    }
}

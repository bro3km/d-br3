import QtQuick
import QtQuick.Layouts

// Action button of the full phone panel (Ring, Send file, ...), PhonePanel.qml.
Rectangle {
    id: root

    // LineIcon name
    property string icon
    property string label
    // Size factor of the panel
    property real factor: 1

    signal clicked()

    Layout.fillWidth: true
    implicitHeight: Math.round(34 * factor)
    radius: Theme.radius
    color: mouse.containsMouse && enabled ? Qt.lighter(Theme.card, 1.6) : Theme.card
    opacity: enabled ? 1 : 0.4

    Row {
        x: Math.round(10 * root.factor)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.round(8 * root.factor)

        LineIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: root.icon
            size: Math.round(14 * root.factor)
        }
        PhoneText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            font.pixelSize: Math.round(12 * root.factor)
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        onClicked: root.clicked()
    }
}

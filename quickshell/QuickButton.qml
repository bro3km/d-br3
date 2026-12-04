import QtQuick
import QtQuick.Layouts

// Quick button of the quick settings (like br3-dots): icon + short text,
// tinted with the accent colour while on. Right click is the second action (e.g. on/off).
Rectangle {
    id: root

    property string icon
    property int iconLevel: 0
    property real iconStrength: -1
    property string label
    property bool on: false

    signal clicked
    signal rightClicked

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitHeight: Theme.ps(46)
    radius: Theme.radius
    color: on ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, mouse.containsMouse ? 0.3 : 0.2)
        : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : Qt.rgba(1, 1, 1, 0.05)
    Behavior on color { ColorAnimation { duration: 150 } }

    Row {
        anchors.centerIn: parent
        spacing: 7

        LineIcon {
            // Empty icon: text only, Row drops the hidden item and its spacing
            visible: root.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: root.icon
            level: root.iconLevel
            strength: root.iconStrength
            color: root.on ? Theme.accent : Theme.foreground
            size: Theme.ps(18)
        }
        Label {
            // Empty label: icon only, Row drops the hidden item and its spacing
            visible: root.label !== ""
            width: Math.min(implicitWidth, root.width - Theme.ps(50))
            text: root.label
            // Labels can be outside names (SSIDs, devices, VPNs): never render them as rich text
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: m => m.button === Qt.RightButton ? root.rightClicked() : root.clicked()
    }
}

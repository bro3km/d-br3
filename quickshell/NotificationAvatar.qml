import Quickshell.Widgets
import QtQuick

// Picture of a notification (rounded square); bell icon while there is none (or it fails to load).
// `source` is already checked (Notifications.iconSource).
ClippingRectangle {
    id: root

    property string source
    property int size: Theme.ps(24)

    implicitWidth: size
    implicitHeight: size
    // Rounded square like the terminals (radius 8)
    radius: Theme.radius
    color: Theme.card

    Image {
        id: image
        anchors.fill: parent
        source: root.source
        visible: status === Image.Ready
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(root.size * 2, root.size * 2)
    }
    LineIcon {
        anchors.centerIn: parent
        visible: !image.visible
        name: "bell"
        size: Math.round(root.size * 0.55)
        color: Theme.dimmed
    }
}

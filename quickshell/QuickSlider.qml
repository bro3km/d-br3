import QtQuick

// Thin slider of the quick settings (like br3-dots): icon (clickable), bar, percent on the right.
Item {
    id: root

    property string icon
    property int iconLevel: 0
    property real value: 0
    property bool dimmed: false

    signal moved(real value)
    signal iconClicked

    implicitHeight: Theme.ps(28)

    LineIcon {
        id: icon
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 3
        width: Theme.ps(20)
        name: root.icon
        level: root.iconLevel
        size: Theme.ps(17)
        color: root.dimmed ? Theme.dimmed : Theme.foreground

        MouseArea {
            anchors.fill: parent
            anchors.margins: -6
            cursorShape: Qt.PointingHandCursor
            onClicked: root.iconClicked()
        }
    }

    Item {
        id: track
        anchors.left: icon.right
        anchors.leftMargin: Theme.ps(14)
        anchors.right: percent.left
        anchors.rightMargin: Theme.ps(10)
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.ps(18)

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.16)

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, root.value))
                height: parent.height
                radius: parent.radius
                color: root.dimmed ? Theme.dimmed : Theme.foreground
                Behavior on width { enabled: !drag.pressed; NumberAnimation { duration: 120 } }
            }
        }

        MouseArea {
            id: drag
            anchors.fill: parent
            anchors.topMargin: -6
            anchors.bottomMargin: -6
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function update(mouse) {
                root.moved(Math.max(0, Math.min(1, mouse.x / track.width)));
            }
            onPressed: m => update(m)
            onPositionChanged: m => { if (pressed) update(m) }
            onWheel: w => root.moved(Math.max(0, Math.min(1, root.value + (w.angleDelta.y > 0 ? 0.05 : -0.05))))
        }
    }

    Label {
        id: percent
        anchors.right: parent.right
        width: Theme.ps(38)
        horizontalAlignment: Text.AlignRight
        text: Math.round(root.value * 100) + "%"
        color: root.dimmed ? Theme.dimmed : Theme.foreground
        font.pixelSize: 11
    }
}

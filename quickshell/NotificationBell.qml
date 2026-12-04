import QtQuick

// Bell in the status pill, first icon (Status.qml, Bar.qml): opens the notification panel,
// the rest of the pill opens the quick settings. Hover = circle around the bell only. Crossed
// out while do not disturb is on, a dot in the accent colour while there are unread
// notifications.
Item {
    id: root

    property bool dnd: false
    property bool unread: false
    // Click area reaches this far to the left (the pill's padding), so the pill's own hover
    // does not light up there
    property int reach: 12
    readonly property bool hovered: mouse.containsMouse

    signal clicked

    implicitWidth: icon.implicitWidth
    implicitHeight: icon.implicitHeight

    // Hover circle, 20 px = pill height
    Rectangle {
        anchors.centerIn: parent
        width: 20
        height: 20
        radius: 10
        color: Theme.hover
        opacity: mouse.containsMouse ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    LineIcon {
        id: icon
        size: Theme.barFontSize + 2
        name: root.dnd ? "bellOff" : "bell"
    }

    // Unread notifications
    Rectangle {
        visible: root.unread
        x: parent.width - 5
        y: -4
        width: 9
        height: 9
        radius: 4.5
        color: Theme.accent
        border.width: 2
        border.color: Theme.background
    }

    MouseArea {
        id: mouse
        x: -root.reach
        y: (root.height - 20) / 2
        width: root.width + root.reach + 3
        height: 20
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}

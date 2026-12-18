import QtQuick

// Cup in the status pill, right after the bell (Status.qml): shown while stay awake is on
// (StayAwake.qml), a click switches it off. Own hover circle and click area like the bell, so
// the click does not open the quick settings. Hidden (no space) while off.
Item {
    id: root

    readonly property bool hovered: mouse.containsMouse

    visible: StayAwake.on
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
        name: "coffee"
        color: Theme.accent
    }

    MouseArea {
        id: mouse
        x: 0
        y: (root.height - 20) / 2
        width: root.width + 3
        height: 20
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: StayAwake.on = false
    }
}

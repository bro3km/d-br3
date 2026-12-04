import QtQuick

// Rounded area that lights up on hover, like the buttons in GNOME's top bar.
Rectangle {
    id: root

    default property alias content: row.data
    property alias hovered: mouse.containsMouse
    property int padding: 12
    property int rowSpacing: 12

    signal clicked(var mouse)
    signal wheel(var wheel)

    implicitWidth: row.implicitWidth + padding * 2
    implicitHeight: Theme.barHeight - 8
    radius: height / 2
    color: mouse.containsMouse ? Theme.hover : "transparent"

    Behavior on color { ColorAnimation { duration: 150 } }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: m => root.clicked(m)
        onWheel: w => root.wheel(w)
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: root.rowSpacing
    }
}

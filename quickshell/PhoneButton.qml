import QtQuick
import QtQuick.Shapes

// Phone button left of the status pill: the ring shows the phone's battery, the dot
// notifications on the phone; greyed out while no phone is reachable (Phone.qml).
// Left click opens the phone panel, right click its menu (PhonePanel.qml, Bar.qml).
Rectangle {
    id: root

    signal clicked(var mouse)

    implicitWidth: 22
    implicitHeight: 22
    radius: 11
    color: mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.25) : Theme.hover
    opacity: Phone.connected ? 1 : 0.4

    Behavior on color { ColorAnimation { duration: 150 } }
    Behavior on opacity { NumberAnimation { duration: 150 } }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // Track
        ShapePath {
            strokeColor: Qt.rgba(1, 1, 1, 0.2)
            strokeWidth: 2
            fillColor: "transparent"
            PathAngleArc { centerX: 11; centerY: 11; radiusX: 9; radiusY: 9; startAngle: 0; sweepAngle: 360 }
        }
        // Battery, clockwise from the top
        ShapePath {
            strokeColor: Phone.charge > 0 ? Theme.accent : "transparent"
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: 11
                centerY: 11
                radiusX: 9
                radiusY: 9
                startAngle: -90
                sweepAngle: 360 * Math.max(0, Math.min(100, Phone.charge)) / 100
            }
        }
    }

    // Phone outline, 10 px (24 unit view box)
    Shape {
        anchors.centerIn: parent
        width: 10
        height: 10
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            scale: Qt.size(10 / 24, 10 / 24)
            strokeColor: Theme.foreground
            strokeWidth: 1.4
            fillColor: "transparent"
            PathSvg { path: "M8 2h8a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z" }
        }
    }

    // Notifications on the phone
    Rectangle {
        visible: Phone.connected && Phone.notifications.length > 0
        x: parent.width - width + 1
        y: -1
        width: 10
        height: 10
        radius: 5
        color: Theme.accent
        border.width: 2
        border.color: Theme.background
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => root.clicked(m)
    }
}

// Face unlock symbol, drawn (no emoji, no icon font) like the Tabler icons mood-smile, mood-happy,
// mood-confuzed and user: shown in the face tile of the login card.
// mood: "smile" (scanning), "happy" (recognized), "confused" (not recognized), "person" (face unlock off)
// pulse: breathes while the camera is looking for a face; shake(): wobbles once sideways (face not recognized)
import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property string mood: "smile"
    property color color: LockTheme.accent
    property real stroke: 2
    property bool pulse: false
    readonly property bool face: mood !== "person"
    implicitWidth: 28
    implicitHeight: 28

    function shake() { shakeAnim.restart() }

    SequentialAnimation on opacity {
        running: root.pulse
        loops: Animation.Infinite
        onRunningChanged: if (!running) root.opacity = 1
        Anim { to: 0.35; duration: 700 }
        Anim { to: 1; duration: 700 }
    }

    // Only moves the drawing, not the item, so layouts and anchors around it never shift
    transform: Translate { id: shift }
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: shift; property: "x"; to: -root.width * 0.2; duration: 50 }
        NumberAnimation { target: shift; property: "x"; to: root.width * 0.2; duration: 80 }
        NumberAnimation { target: shift; property: "x"; to: -root.width * 0.12; duration: 70 }
        NumberAnimation { target: shift; property: "x"; to: 0; duration: 100; easing.type: Easing.OutQuad }
    }

    // Face outline
    Rectangle {
        visible: root.face
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: root.stroke
        border.color: root.color
    }

    // Eyes (a bit higher when happy)
    Repeater {
        model: root.face ? [-1, 1] : []
        Rectangle {
            required property int modelData
            width: root.stroke * 1.2
            height: width
            radius: width / 2
            color: root.color
            x: root.width / 2 + modelData * root.width * 0.17 - width / 2
            y: root.height * (root.mood === "happy" ? 0.33 : 0.39) - height / 2
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // Smile: a small arc
        ShapePath {
            strokeColor: root.mood === "smile" ? root.color : "transparent"
            strokeWidth: root.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: root.width * 0.36
            startY: root.height * 0.66
            PathArc {
                x: root.width * 0.64
                y: root.height * 0.66
                radiusX: root.width * 0.19
                radiusY: root.width * 0.19
                direction: PathArc.Counterclockwise
            }
        }
        // Happy: open mouth, half a circle closed at the top
        ShapePath {
            strokeColor: root.mood === "happy" ? root.color : "transparent"
            strokeWidth: root.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            startX: root.width * 0.28
            startY: root.height * 0.56
            PathArc {
                x: root.width * 0.72
                y: root.height * 0.56
                radiusX: root.width * 0.22
                radiusY: root.width * 0.22
                direction: PathArc.Counterclockwise
            }
            PathLine { x: root.width * 0.28; y: root.height * 0.56 }
        }
        // Confused: a flat, slanted curve
        ShapePath {
            strokeColor: root.mood === "confused" ? root.color : "transparent"
            strokeWidth: root.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: root.width * 0.33
            startY: root.height * 0.72
            PathArc {
                x: root.width * 0.67
                y: root.height * 0.64
                radiusX: root.width * 0.56
                radiusY: root.width * 0.56
            }
        }
        // Person: head and shoulders
        ShapePath {
            strokeColor: root.face ? "transparent" : root.color
            strokeWidth: root.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.width * 0.5
                centerY: root.height * 0.22
                radiusX: root.width * 0.22
                radiusY: root.width * 0.22
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.face ? "transparent" : root.color
            strokeWidth: root.stroke
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            startX: root.width * 0.17
            startY: root.height
            PathLine { x: root.width * 0.17; y: root.height * 0.89 }
            PathArc { x: root.width * 0.39; y: root.height * 0.67; radiusX: root.width * 0.22; radiusY: root.width * 0.22 }
            PathLine { x: root.width * 0.61; y: root.height * 0.67 }
            PathArc { x: root.width * 0.83; y: root.height * 0.89; radiusX: root.width * 0.22; radiusY: root.width * 0.22 }
            PathLine { x: root.width * 0.83; y: root.height }
        }
    }
}

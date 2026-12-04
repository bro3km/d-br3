// Glow of the song cover: a round, soft cloud of colour around the cover (target) that fades out towards the edge.
// The card background is otherwise unchanged. The cover is heavily blurred over a round area (size) centred on
// the cover and faded out with a round gradient, so no square shape shows. Our covers are smaller and our glass
// darker than in br3-dots, so the cards set size, strength and saturation higher to look like there.
// Fills the parent (the card) with its rounding. Everything is static and drawn only once.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell.Widgets

ClippingRectangle {
    id: root
    property string source
    property Item target
    // Diameter of the cloud, strength (opacity), extra saturation and the opaque core (share of the radius)
    property real size: (target?.width ?? 0) * 3
    property real strength: LockTheme.dark ? 0.55 : 0.45
    property real saturation: 0.3
    property real core: 0.3
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, parent.radius - 1)
    color: "transparent"
    opacity: target && img.status === Image.Ready ? strength : 0
    visible: opacity > 0
    Behavior on opacity { Anim { duration: LockTheme.animNormal } }

    // Centre of the cover in this item's coordinates (the loop reads x/y of all parents, so it stays up to date)
    readonly property point center: {
        if (!target) return Qt.point(0, 0);
        let x = target.width / 2, y = target.height / 2;
        for (let it = target; it && it !== root.parent; it = it.parent) { x += it.x; y += it.y; }
        return Qt.point(x - root.x, y - root.y);
    }

    Item {
        id: cloud
        readonly property real size: Math.max(1, root.size)
        width: size
        height: size
        x: root.center.x - size / 2
        y: root.center.y - size / 2

        Image {
            id: img
            anchors.fill: parent
            visible: false
            source: root.source
            sourceSize.width: 32
            sourceSize.height: 32
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        // Round gradient: opaque inside, fading to transparent from the cover edge outwards
        Shape {
            id: fade
            anchors.fill: parent
            visible: false
            layer.enabled: true
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: cloud.size / 2
                    centerY: cloud.size / 2
                    centerRadius: cloud.size / 2
                    focalX: cloud.size / 2
                    focalY: cloud.size / 2
                    GradientStop { position: root.core; color: "white" }
                    GradientStop { position: 1; color: "transparent" }
                }
                startX: 0; startY: 0
                PathLine { x: cloud.size; y: 0 }
                PathLine { x: cloud.size; y: cloud.size }
                PathLine { x: 0; y: cloud.size }
                PathLine { x: 0; y: 0 }
            }
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
            saturation: root.saturation
            maskEnabled: true
            maskSource: fade
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
    }
}

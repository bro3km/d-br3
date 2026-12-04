// Glass card for the lock screen widgets: content as a column.
// glow/glowTarget: song cover whose colours flow from the cover into the card (media widget)
// backdrop: strongly blurred background (LockView); the card shows its part of it under the glass, like kitty over niri's blur
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets

Rectangle {
    id: root
    default property alias content: inner.data
    property string glow: ""
    property Item glowTarget: null
    property Item backdrop: null
    // Content column as wide as the card (minus padding), so items with Layout.fillWidth use all of it
    property bool fill: false
    property alias spacing: inner.spacing
    radius: LockTheme.radius
    color: "transparent"
    implicitWidth: inner.implicitWidth + 34
    implicitHeight: inner.implicitHeight + 32

    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        visible: root.backdrop !== null
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: root.backdrop
            live: true
            // Position of the card in the backdrop (the loop reads x/y of all parents, so it follows layout changes)
            sourceRect: {
                if (!root.backdrop) return Qt.rect(0, 0, 0, 0);
                let x = -root.backdrop.x, y = -root.backdrop.y;
                for (let it = root; it && it !== root.backdrop.parent; it = it.parent) { x += it.x; y += it.y; }
                return Qt.rect(x, y, root.width, root.height);
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: LockTheme.glass
    }
    // As big as in br3-dots (3 x its 136 px cover), so it tints about half the card; stronger against the darker glass
    CoverGlow { source: root.glow; target: root.glowTarget; size: 408; strength: 0.8; saturation: 0.6 }
    ColumnLayout {
        id: inner
        anchors.centerIn: parent
        width: root.fill ? root.width - 34 : implicitWidth
        spacing: 10
    }
}

// Power buttons (only the login shows them): compact pills with icon and label, side by side in the middle.
// Both ask first: the first click turns the pill red ("Sure?"), the second one runs it; leaving resets.
// Mouse only, never takes the keyboard focus, so it stays in the password field.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs

RowLayout {
    id: root
    // Buttons to show, in this order: "reboot", "shutdown"
    property var actions: []
    property string confirm: ""
    // Fixed commands, nothing from outside goes into them
    readonly property var all: ({
        reboot:   { label: "Restart",   icon: Icons.restart, cmd: "sleep 0.3; systemctl reboot" },
        shutdown: { label: "Shut down", icon: Icons.power,   cmd: "sleep 0.3; systemctl poweroff" }
    })
    // Same dark ground as the password field
    readonly property color tile: "#161314"
    // Equal pills; they only shrink when the row gets less room. Height limited by the login card
    // (fixed height, with smiley, user and password field above)
    readonly property int pillWidth: 132
    readonly property int pillHeight: 48
    spacing: 12

    function run(id) {
        if (confirm !== id) { confirm = id; return; }
        confirm = "";
        Quickshell.execDetached(["sh", "-c", all[id].cmd]);
    }

    Repeater {
        // Own keys only, so no inherited name ("toString" …) gets through
        model: root.actions.filter(id => Object.prototype.hasOwnProperty.call(root.all, id))
        Rectangle {
            id: button
            required property string modelData
            readonly property bool asking: root.confirm === modelData
            Layout.fillWidth: true
            Layout.maximumWidth: root.pillWidth
            implicitWidth: root.pillWidth
            implicitHeight: root.pillHeight
            radius: LockTheme.radius
            color: asking ? LockTheme.alpha(LockTheme.red, 0.85)
                : ma.containsMouse ? Qt.tint(root.tile, LockTheme.alpha(LockTheme.fg, 0.1)) : root.tile
            border.width: 1
            border.color: asking ? "transparent" : LockTheme.line
            Behavior on color { CAnim {} }
            RowLayout {
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 16)
                spacing: 8
                Ico {
                    icon: root.all[button.modelData].icon
                    size: 20
                    color: button.asking ? "#ffffff" : ma.containsMouse ? LockTheme.fg : LockTheme.fg2
                }
                Txt {
                    Layout.fillWidth: true
                    text: button.asking ? "Sure?" : root.all[button.modelData].label
                    color: button.asking ? "#ffffff" : ma.containsMouse ? LockTheme.fg : LockTheme.fg2
                }
            }
            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onExited: root.confirm = ""
                onClicked: root.run(button.modelData)
            }
        }
    }
}

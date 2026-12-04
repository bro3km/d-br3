import QtQuick

// Workspace indicator: numbers, the active workspace a wide filled pill.
// Clicking the empty area opens the niri overview (like "Activities").
Pill {
    id: root

    required property string output
    readonly property var workspaces: Niri.workspacesFor(output)

    implicitHeight: Theme.barHeight - 6
    padding: 5
    onClicked: Niri.toggleOverview()

    Row {
        spacing: 4
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
            // Model is the count, so the dots stay when a workspace is switched
            // (no rebuild on every niri event, and width/colour animate)
            model: root.workspaces.length

            Rectangle {
                required property int index
                readonly property var ws: root.workspaces[index] ?? ({})

                anchors.verticalCenter: parent.verticalCenter
                width: ws.is_active ? 20 : 14
                height: 14
                radius: 7
                color: ws.is_urgent ? Theme.critical
                     : ws.is_active ? Theme.foreground
                     : dot.containsMouse ? Theme.hover
                     : "transparent"

                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 150 } }

                Label {
                    anchors.centerIn: parent
                    text: ws.idx ?? ""
                    font.pixelSize: 10
                    font.weight: ws.is_active ? Font.Bold : Font.Normal
                    color: ws.is_active || ws.is_urgent ? Theme.background
                         : dot.containsMouse ? Theme.foreground
                         : Theme.dimmed
                }

                MouseArea {
                    id: dot
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: Niri.focusWorkspace(ws)
                }
            }
        }
    }
}

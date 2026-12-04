pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Widgets
import QtQuick

// Folder in the dock (Dock.qml): a rounded square (unlike the round apps) with the first four app
// icons in a 2×2 grid, one dot while any of its apps has a window (accent while one is focused). A click opens it.
Item {
    id: root

    // { folder: name, apps: [desktop ids] } from DockState.items
    property var folder: ({ folder: "", apps: [] })

    // (V4 has no Array.flatMap)
    readonly property var windows: [].concat(...folder.apps.map(id => DockState.groups[id] ?? []))
    readonly property bool focused: windows.some(w => w.is_focused)

    // Top centre of the folder in window coordinates
    signal clicked(point pos)

    implicitWidth: Theme.ps(48)
    implicitHeight: Theme.ps(56)

    // Same size and fill as the round app backdrops (DockItem.qml), but square
    Rectangle {
        width: Theme.ps(48)
        height: Theme.ps(48)
        radius: Theme.radius
        color: mouse.containsMouse ? Theme.hover : Qt.alpha(Theme.foreground, 0.1)
        Behavior on color { ColorAnimation { duration: 150 } }

        Grid {
            anchors.centerIn: parent
            columns: 2
            spacing: 2

            Repeater {
                model: root.folder.apps.slice(0, 4)

                IconImage {
                    required property string modelData
                    implicitSize: Theme.ps(18)
                    asynchronous: true
                    source: {
                        // Look the entry up again when the desktop entries reload
                        if (DesktopEntries.applications.values.length === 0)
                            return "";
                        return Quickshell.iconPath(DesktopEntries.byId(modelData)?.icon ?? "", "application-x-executable");
                    }
                }
            }
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.ps(52)
        width: 3
        height: 3
        radius: 1.5
        visible: root.windows.length > 0
        color: root.focused ? Theme.accent : Theme.foreground
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked(root.mapToItem(null, root.width / 2, 0))
    }
}

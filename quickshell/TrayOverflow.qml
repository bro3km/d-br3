import Quickshell
import Quickshell.Wayland
import QtQuick

// Tray icons that don't fit in the bar: grid with 4 columns below the "+N" pill (TrayMore.qml).
// The icons behave like in the bar (TrayIcon.qml). Click outside or Esc closes it.
Scope {
    id: root

    property var screen
    property bool open: false
    // Tray items shown in the grid
    property var items: []
    // TrayMenu for the right click
    property var menu
    // Centre of the pill in bar coordinates, the card hangs below it
    property real anchorX: 0

    // An empty overflow closes the grid, it must not reopen by itself later
    onItemsChanged: if (items.length === 0) open = false

    LazyLoader {
        active: root.open && root.items.length > 0

        PanelWindow {
            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            // Below the Overlay layer of TrayMenu, so its menu lies above the grid
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-trayoverflow"

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: root.open = false
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.open = false
            }

            Rectangle {
                id: card
                x: Math.max(6, Math.min(parent.width - width - 6, root.anchorX - width / 2))
                y: Theme.barHeight + 6
                width: grid.width + 10
                height: grid.height + 10
                radius: Theme.radius
                color: Theme.surface

                // Swallow clicks so they don't close the popup
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Grid {
                    id: grid
                    anchors.centerIn: parent
                    columns: 4
                    spacing: 0

                    Repeater {
                        model: root.items

                        TrayIcon {
                            width: 24
                            height: 24
                            radius: 6
                            menu: root.menu
                        }
                    }
                }
            }
        }
    }
}

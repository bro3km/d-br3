pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Widgets
import QtQuick

// One app in the dock (Dock.qml): icon and a dot per open window (up to 3, accent while one of
// them is focused). Left click focuses its window (the next one on each click) or starts the
// app, right click asks for the menu.
Item {
    id: root

    // Desktop entry id, "" for running apps without an entry
    property string entryId: ""
    // niri app_id, only for apps without an entry (window lookup key and icon name)
    property string appId: ""

    readonly property DesktopEntry entry: {
        // Look the entry up again when the desktop entries reload
        if (!entryId || DesktopEntries.applications.values.length === 0)
            return null;
        return DesktopEntries.byId(entryId);
    }
    readonly property var windows: DockState.groups[entryId || "app:" + appId] ?? []
    readonly property bool focused: windows.some(w => w.is_focused)

    // Top centre of the icon in window coordinates
    signal menuRequested(point pos)

    implicitWidth: Theme.ps(48)
    implicitHeight: Theme.ps(56)

    // Round backdrop like Dash to Dock, the dots sit below it
    Rectangle {
        width: Theme.ps(48)
        height: Theme.ps(48)
        radius: width / 2
        color: mouse.containsMouse ? Theme.hover : Qt.alpha(Theme.foreground, 0.1)
        Behavior on color { ColorAnimation { duration: 150 } }

        IconImage {
            anchors.centerIn: parent
            implicitSize: Theme.ps(32)
            asynchronous: true
            source: Quickshell.iconPath(root.entry?.icon || root.appId, "application-x-executable")
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.ps(52)
        spacing: 3

        Repeater {
            model: Math.min(3, root.windows.length)

            Rectangle {
                width: 3
                height: 3
                radius: 1.5
                color: root.focused ? Theme.accent : Theme.foreground
                Behavior on color { ColorAnimation { duration: 150 } }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => {
            if (m.button === Qt.RightButton)
                root.menuRequested(root.mapToItem(null, root.width / 2, 0));
            else
                DockState.activate(root.entryId, root.windows);
        }
    }
}

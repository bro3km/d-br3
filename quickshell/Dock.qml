pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick

// Dock at the bottom of a screen, like GNOME's Dash to Dock: app grid button (fuzzel), pinned
// apps and folders (DockState.qml), a line, then running apps that aren't pinned.
// Intellihide: shown while no window on this screen's active workspace covers it, otherwise it
// slides out. niri's IPC only gives floating windows a position (tile_pos_in_workspace_view);
// tiled windows report just their size, but always fill the height down to the gap, so any tiled
// window counts as covering. The bottom edge of the screen brings the dock back.
// Blur and shadow come from niri's layer-rule (niri/conf.d/window-rules.kdl).
Scope {
    id: root

    property ShellScreen screen
    readonly property string output: screen?.name ?? ""

    // Distance to the bottom edge, like the window gaps
    readonly property int gap: 10
    readonly property int padding: 5

    // Screen position of the dock while shown
    readonly property real dockLeft: ((screen?.width ?? 0) - dockWin.implicitWidth) / 2
    readonly property real dockTop: (screen?.height ?? 0) - gap - dockWin.implicitHeight

    readonly property bool covered: {
        const ws = Niri.workspaces.find(w => w.output === root.output && w.is_active);
        if (!ws)
            return false;
        const x0 = dockLeft;
        const x1 = dockLeft + dockWin.implicitWidth;
        const y0 = dockTop;
        const y1 = dockTop + dockWin.implicitHeight;
        return Niri.windows.some(w => {
            if (w.workspace_id !== ws.id)
                return false;
            if (w.rect === null)
                return true;
            const r = w.rect;
            return r[0] < x1 && r[0] + r[2] > x0 && r[1] < y1 && r[1] + r[3] > y0;
        });
    }

    // Brought back by the mouse; cleared a moment after it leaves
    property bool revealed: false
    readonly property bool hovered: dockHover.hovered || edgeHover.hovered
    onHoveredChanged: {
        if (hovered) {
            hideTimer.stop();
            revealed = true;
        } else {
            hideTimer.restart();
        }
    }

    // Context menu: { entryId, inFolder, x, y (screen), page: "main" | "folders" }, null while closed
    property var menu: null
    // Name of the opened folder and the screen x of its centre
    property string folderName: ""
    property real folderX: 0
    readonly property bool popupOpen: menu !== null || folderName !== ""

    readonly property bool shown: !covered || revealed || popupOpen

    // Bottom margin of the dock, slides below the screen edge while hidden (shadow included)
    property real offset: shown ? gap : -(dockWin.implicitHeight + 40)
    Behavior on offset { NumberAnimation { id: slide; duration: 250; easing.type: Easing.OutCubic } }

    function openMenu(entryId, inFolder, x, y) {
        // Running apps without a desktop entry have nothing to pin
        if (entryId)
            menu = { entryId: entryId, inFolder: inFolder, x: x, y: y, page: "main" };
    }

    function closePopups() {
        menu = null;
        folderName = "";
    }

    function back() {
        if (menu !== null && menu.page !== "main")
            menu = Object.assign({}, menu, { page: "main" });
        else if (menu !== null)
            menu = null;
        else
            folderName = "";
    }

    function runAction(row) {
        const id = menu.entryId;
        if (row.action === "folders") {
            menu = Object.assign({}, menu, { page: "folders" });
            return;
        }
        if (row.action === "pin")
            DockState.pin(id);
        else if (row.action === "unpin")
            DockState.unpin(id);
        else if (row.action === "unfolder")
            DockState.removeFromFolder(id);
        else if (row.action === "folder")
            DockState.addToFolder(id, row.folder);
        menu = null;
    }

    readonly property var menuRows: {
        const m = menu;
        if (m === null)
            return [];
        if (m.page === "folders") {
            return DockState.items
                .filter(it => typeof it !== "string" && !it.apps.includes(m.entryId))
                .map(it => ({ label: it.folder, action: "folder", folder: it.folder }))
                .concat([{ label: "New folder", action: "folder", folder: "" }]);
        }
        const rows = [];
        if (m.inFolder)
            rows.push({ label: "Remove from folder", action: "unfolder" });
        if (DockState.isPinned(m.entryId))
            rows.push({ label: "Unpin", action: "unpin" });
        else
            rows.push({ label: "Pin to dock", action: "pin" });
        rows.push({ label: "Add to folder", action: "folders", more: true });
        return rows;
    }

    readonly property var openFolder: folderName === "" ? null
        : DockState.items.find(it => typeof it !== "string" && it.folder === folderName) ?? null
    // The folder is gone (its last app was moved out)
    onOpenFolderChanged: if (openFolder === null) folderName = ""

    Timer {
        id: hideTimer
        interval: 600
        onTriggered: root.revealed = false
    }

    PanelWindow {
        id: dockWin

        screen: root.screen
        anchors.bottom: true
        margins.bottom: Math.round(root.offset)
        implicitWidth: row.implicitWidth + 2 * root.padding
        implicitHeight: row.implicitHeight + 2 * root.padding
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.shown || slide.running
        WlrLayershell.layer: WlrLayer.Top
        // Own namespace for niri's layer-rule (blur, shadow)
        WlrLayershell.namespace: "quickshell-dock"

        Rectangle {
            anchors.fill: parent
            // Pill like Dash to Dock (niri layer-rule: geometry-corner-radius must match for the blur)
            radius: height / 2
            // See-through for the blur behind it, like the notifications
            color: Qt.alpha(Theme.surface, 0.85)

            HoverHandler {
                id: dockHover
            }

            Row {
                id: row
                x: root.padding
                y: root.padding
                spacing: Theme.ps(8)

                // App grid: 3×3 dots like GNOME's "Show Apps", on the same circle as the apps
                Item {
                    implicitWidth: Theme.ps(48)
                    implicitHeight: Theme.ps(56)

                    Rectangle {
                        width: Theme.ps(48)
                        height: Theme.ps(48)
                        radius: width / 2
                        color: gridMouse.containsMouse ? Theme.hover : Qt.alpha(Theme.foreground, 0.1)
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Grid {
                            anchors.centerIn: parent
                            columns: 3
                            spacing: 3

                            Repeater {
                                model: 9

                                Rectangle {
                                    width: 3
                                    height: 3
                                    radius: 1.5
                                    color: Theme.foreground
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: gridMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: DockState.openAppGrid()
                    }
                }

                Repeater {
                    model: DockState.items

                    Loader {
                        id: pinned

                        required property var modelData

                        sourceComponent: typeof modelData === "string" ? pinnedApp : pinnedFolder

                        Component {
                            id: pinnedApp

                            DockItem {
                                entryId: pinned.modelData
                                onMenuRequested: p => root.openMenu(entryId, false, root.dockLeft + p.x, root.dockTop + p.y)
                            }
                        }

                        Component {
                            id: pinnedFolder

                            DockFolder {
                                folder: pinned.modelData
                                onClicked: p => {
                                    root.menu = null;
                                    root.folderX = root.dockLeft + p.x;
                                    root.folderName = root.folderName === folder.folder ? "" : folder.folder;
                                }
                            }
                        }
                    }
                }

                // Line between pinned and running apps
                Item {
                    visible: DockState.running.length > 0
                    implicitWidth: Theme.ps(9)
                    implicitHeight: Theme.ps(56)

                    // Centred on the circles, not on the dots below them
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (Theme.ps(48) - height) / 2
                        width: 1
                        height: Theme.ps(24)
                        color: Theme.line
                    }
                }

                Repeater {
                    model: DockState.running

                    DockItem {
                        required property string modelData
                        entryId: modelData.startsWith("app:") ? "" : modelData
                        appId: modelData.startsWith("app:") ? modelData.slice(4) : ""
                        onMenuRequested: p => root.openMenu(entryId, false, root.dockLeft + p.x, root.dockTop + p.y)
                    }
                }
            }
        }
    }

    // Bottom edge that brings the dock back: 1 px while hidden, bridges the gap while revealed
    PanelWindow {
        screen: root.screen
        anchors.bottom: true
        implicitWidth: dockWin.implicitWidth
        implicitHeight: root.revealed ? root.gap : 1
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "quickshell-dock-edge"

        Item {
            anchors.fill: parent

            HoverHandler {
                id: edgeHover
            }
        }
    }

    // Context menu and folder popup
    LazyLoader {
        active: root.popupOpen

        PanelWindow {
            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-dock-menu"

            // Click outside the cards (any button) closes everything
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: root.closePopups()
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.back()
            }

            // Folder popup: the folder's apps above the dock
            Rectangle {
                id: folderCard

                readonly property var apps: root.openFolder?.apps ?? []
                readonly property int columns: Math.max(1, Math.min(4, apps.length))

                visible: root.openFolder !== null
                width: columns * Theme.ps(84) + 10
                height: Theme.ps(40) + Math.ceil(apps.length / columns) * Theme.ps(88) + 5
                x: Math.max(6, Math.min(parent.width - width - 6, root.folderX - width / 2))
                y: root.dockTop - height - 6
                radius: Theme.radius
                color: Theme.surface

                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the popup
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Label {
                    anchors.top: parent.top
                    anchors.verticalCenter: undefined
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: Theme.ps(10)
                    text: root.folderName
                    font.weight: Font.Bold
                }

                Grid {
                    x: 5
                    y: Theme.ps(40)
                    columns: folderCard.columns

                    Repeater {
                        model: folderCard.apps

                        Item {
                            id: app

                            required property string modelData
                            readonly property DesktopEntry entry: {
                                // Look the entry up again when the desktop entries reload
                                if (DesktopEntries.applications.values.length === 0)
                                    return null;
                                return DesktopEntries.byId(modelData);
                            }

                            width: Theme.ps(84)
                            height: Theme.ps(88)

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: appMouse.containsMouse ? Theme.hover : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            IconImage {
                                x: (parent.width - implicitSize) / 2
                                y: Theme.ps(8)
                                implicitSize: Theme.ps(48)
                                asynchronous: true
                                source: Quickshell.iconPath(app.entry?.icon ?? "", "application-x-executable")
                            }

                            Label {
                                anchors.verticalCenter: undefined
                                x: 3
                                y: Theme.ps(62)
                                width: parent.width - 6
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: app.entry?.name ?? ""
                            }

                            MouseArea {
                                id: appMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: m => {
                                    if (m.button === Qt.RightButton) {
                                        const p = app.mapToItem(null, app.width / 2, 0);
                                        root.openMenu(app.modelData, true, p.x, p.y);
                                    } else {
                                        DockState.activate(app.modelData, DockState.groups[app.modelData] ?? []);
                                        root.closePopups();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Context menu above the clicked icon
            Rectangle {
                visible: root.menu !== null
                width: Theme.ps(220)
                height: menuList.implicitHeight + 10
                x: Math.max(6, Math.min(parent.width - width - 6, (root.menu?.x ?? 0) - width / 2))
                y: Math.max(6, (root.menu?.y ?? 0) - height - 6)
                radius: Theme.radius
                color: Theme.surface

                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the menu
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Column {
                    id: menuList
                    x: 5
                    y: 5
                    width: parent.width - 10

                    Repeater {
                        model: root.menuRows

                        Rectangle {
                            id: menuRow

                            required property var modelData

                            width: menuList.width
                            height: Theme.ps(34)
                            radius: 6
                            color: rowMouse.containsMouse ? Theme.hover : "transparent"

                            Label {
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.ps(10)
                                anchors.right: arrow.left
                                anchors.rightMargin: 6
                                text: menuRow.modelData.label
                                elide: Text.ElideRight
                            }

                            LineIcon {
                                id: arrow
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.ps(10)
                                width: menuRow.modelData.more ? implicitWidth : 0
                                visible: menuRow.modelData.more === true
                                name: "chevronRight"
                                color: Theme.dimmed
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.runAction(menuRow.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}

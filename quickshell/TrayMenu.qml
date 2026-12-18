import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick

// Context menu of a tray icon in the style of the quick settings (instead of the native Qt menu).
// Submenus open in place, with a back row at the top.
Scope {
    id: root

    property var screen
    // Menu of the tray item (SystemTrayItem.menu), null for items without one (only the pin row is shown)
    property var menu: null
    // Tray item the menu belongs to, null while closed; the menu closes when the item disappears
    property SystemTrayItem owner: null
    // A destroyed tray item resets the typed property to null
    onOwnerChanged: if (!owner) close()
    // Owner of the menu still on screen (also while it folds back)
    property SystemTrayItem shownOwner: null
    // Right edge of the tray icon in bar coordinates, the card is aligned to it
    property real anchorX: 0
    // Opened submenus, the last one is shown
    property var stack: []

    function show(menu, x, owner) {
        stack = [];
        anchorX = x;
        root.shownOwner = owner;
        root.owner = owner;
        root.menu = menu;
    }

    // menu, stack and shownOwner stay while the menu folds back (Reveal), show() resets them
    function close() {
        owner = null;
    }

    // DBus menus mark mnemonics with "_" ("__" is a literal underscore)
    function plain(text) {
        return text.replace(/__/g, "\u0000").replace(/_/g, "").replace(/\u0000/g, "_");
    }

    Connections {
        target: SystemTray.items

        function onValuesChanged() {
            if (root.owner !== null && !SystemTray.items.values.includes(root.owner))
                root.close();
        }
    }

    LazyLoader {
        id: loader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.owner !== null || keep

        PanelWindow {
            id: win

            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-traymenu"

            // Click outside the menu (also on the bar, any button) closes it
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: root.close()
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.stack.length > 0 ? root.stack = root.stack.slice(0, -1) : root.close()
            }

            QsMenuOpener {
                id: opener
                menu: root.stack.length > 0 ? root.stack[root.stack.length - 1] : root.menu
            }

            Reveal {
                id: reveal
                x: Math.max(6, Math.min(win.width - width - 6, root.anchorX - width))
                y: Theme.barHeight + 6
                open: root.owner !== null
                onAliveChanged: loader.keep = alive
            }

            Rectangle {
                id: card
                parent: reveal.holder
                width: Theme.ps(260)
                // Limited to the space below the bar, longer menus scroll (the back row stays fixed)
                height: Math.min(backRow.height + list.implicitHeight + 10, win.height - reveal.y - 6)
                radius: Theme.radius
                color: "#000000"

                // Swallow clicks so they don't close the menu
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                // Back to the parent menu, stays in place while the entries below scroll
                Rectangle {
                    id: backRow
                    visible: root.stack.length > 0
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 5
                    height: visible ? Theme.ps(34) : 0
                    radius: 6
                    color: back.containsMouse ? Theme.hover : "transparent"

                    LineIcon {
                        id: backIcon
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.ps(10)
                        name: "chevronLeft"
                    }
                    Label {
                        anchors.left: backIcon.right
                        anchors.leftMargin: Theme.ps(10)
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.ps(10)
                        text: root.stack.length > 0 ? root.plain(root.stack[root.stack.length - 1].text) : ""
                        elide: Text.ElideRight
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        id: back
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.stack = root.stack.slice(0, -1)
                    }
                }

                Flickable {
                    anchors.top: backRow.bottom
                    anchors.topMargin: 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 5
                    contentWidth: width
                    contentHeight: list.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Column {
                        id: list
                        width: parent.width

                        Repeater {
                            model: opener.children

                            Item {
                                id: entry

                                required property QsMenuEntry modelData
                                readonly property bool checkable: modelData.buttonType !== QsMenuButtonType.None

                                width: list.width
                                height: modelData.isSeparator ? Theme.ps(9) : Theme.ps(34)

                                Rectangle {
                                    visible: entry.modelData.isSeparator
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.ps(20)
                                    height: 1
                                    color: Theme.line
                                }

                                Rectangle {
                                    visible: !entry.modelData.isSeparator
                                    anchors.fill: parent
                                    radius: 6
                                    color: mouse.containsMouse && entry.modelData.enabled ? Theme.hover : "transparent"

                                    // Check mark of checkboxes and radio buttons
                                    LineIcon {
                                        id: check
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.ps(10)
                                        width: entry.checkable ? Theme.ps(18) : 0
                                        visible: entry.checkable
                                        name: entry.modelData.checkState === Qt.Checked ? "check" : ""
                                        color: Theme.accent
                                    }

                                    IconImage {
                                        id: image
                                        anchors.left: check.right
                                        anchors.leftMargin: entry.checkable ? 5 : 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: entry.modelData.icon !== ""
                                        source: entry.modelData.icon
                                        implicitSize: Theme.ps(16)
                                    }

                                    Label {
                                        anchors.left: image.visible ? image.right : check.right
                                        anchors.leftMargin: image.visible || entry.checkable ? Theme.ps(10) : 0
                                        anchors.right: arrow.left
                                        anchors.rightMargin: 6
                                        text: root.plain(entry.modelData.text)
                                        elide: Text.ElideRight
                                        color: entry.modelData.enabled ? Theme.foreground : Theme.dimmed
                                    }

                                    LineIcon {
                                        id: arrow
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.ps(10)
                                        width: entry.modelData.hasChildren ? implicitWidth : 0
                                        visible: entry.modelData.hasChildren
                                        name: "chevronRight"
                                        color: Theme.dimmed
                                    }

                                    MouseArea {
                                        id: mouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: entry.modelData.enabled
                                        onClicked: {
                                            if (entry.modelData.hasChildren) {
                                                root.stack = root.stack.concat([entry.modelData]);
                                            } else {
                                                entry.modelData.triggered();
                                                root.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Pin to the bar, separate from the app's own entries, only on the top level
                        Item {
                            visible: root.stack.length === 0 && opener.children.values.length > 0
                            width: list.width
                            height: Theme.ps(9)

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - Theme.ps(20)
                                height: 1
                                color: Theme.line
                            }
                        }

                        Item {
                            visible: root.stack.length === 0 && root.shownOwner !== null
                            width: list.width
                            height: Theme.ps(34)

                            Rectangle {
                                anchors.fill: parent
                                radius: 6
                                color: pin.containsMouse ? Theme.hover : "transparent"

                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.ps(10)
                                    text: TrayPins.isPinned(root.shownOwner?.id) ? "Unpin" : "Pin"
                                }

                                MouseArea {
                                    id: pin
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        if (root.shownOwner)
                                            TrayPins.toggle(root.shownOwner.id);
                                        root.close();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

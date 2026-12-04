pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Notification panel, opens below the bell button on the right of the bar (like the quick
// settings): header with "Clear all", do not disturb switch, list of the notifications (history
// in Notifications.qml), newest on top. Click outside or Esc closes it.
Scope {
    id: root

    property var screen
    required property var service

    // Open on this screen only (the service holds one output at a time)
    readonly property bool open: service.centerOpen && service.centerOutput === (screen?.name ?? "")

    LazyLoader {
        active: root.open

        PanelWindow {
            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-notificationcenter"

            // Click outside the panel (also on the bar) closes it
            MouseArea {
                anchors.fill: parent
                onClicked: root.service.centerOpen = false
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.service.centerOpen = false
            }

            Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Theme.barHeight + 6
                anchors.rightMargin: 6
                width: Theme.ps(400)
                height: content.implicitHeight + Theme.ps(32)
                radius: Theme.radius
                color: "#000000"
                clip: true

                opacity: 0
                scale: 0.96
                transformOrigin: Item.TopRight
                Component.onCompleted: { opacity = 1; scale = 1 }
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the panel
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.ps(16)
                    spacing: Theme.ps(14)

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            Layout.fillWidth: true
                            text: "Notifications"
                            color: Theme.foreground
                            font.family: Theme.font
                            font.pixelSize: Theme.ps(16)
                            font.weight: Font.DemiBold
                        }

                        Pill {
                            visible: root.service.history.length > 0
                            padding: Theme.ps(12)
                            color: hovered ? Theme.hover : Theme.card
                            onClicked: root.service.clearAll()

                            Text {
                                text: "Clear all"
                                color: Theme.foreground
                                font.family: Theme.font
                                font.pixelSize: Theme.ps(13)
                            }
                        }
                    }

                    // Do not disturb
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Theme.ps(48)
                        radius: Theme.radius
                        color: Theme.card

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.ps(14)
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Do not disturb"
                            color: Theme.foreground
                            font.family: Theme.font
                            font.pixelSize: Theme.ps(Theme.fontSize)
                        }
                        Toggle {
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.ps(14)
                            anchors.verticalCenter: parent.verticalCenter
                            checked: root.service.dnd
                            onToggled: v => root.service.dnd = v
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.ps(60)
                        visible: root.service.history.length === 0
                        text: "No notifications"
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.dimmed
                        font.family: Theme.font
                        font.pixelSize: Theme.ps(Theme.fontSize)
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, Theme.ps(440))
                        visible: count > 0
                        clip: true
                        spacing: Theme.ps(8)
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.service.history

                        delegate: NotificationRow {
                            required property var modelData
                            width: ListView.view.width
                            entry: modelData
                            service: root.service
                            onActivated: root.service.centerOpen = false
                        }
                    }
                }
            }
        }
    }
}

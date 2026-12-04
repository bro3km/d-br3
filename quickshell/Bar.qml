import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: bar

    anchors {
        bottom: false
        top: true
        left: true
        right: true
    }
    implicitHeight: Theme.barHeight
    // Own namespace so niri's layer-rule (shadow) only matches the bar.
    WlrLayershell.namespace: "quickshell-bar"
    color: Theme.background

    // Set by shell.qml (IPC target "bar"). A hidden window also drops the exclusive zone.
    property bool hidden: false
    visible: !hidden
    onHiddenChanged: {
        if (!hidden)
            return;
        quickSettings.open = false;
        notifService.centerOpen = false;
        calendar.open = false;
        // Closes the panel and the menu
        phonePanel.show("", 0);
        tray.closePopups();
    }

    // Set by shell.qml: the notification service (Notifications.qml)
    required property var notifService

    QuickSettings {
        id: quickSettings
        screen: bar.screen
    }

    NotificationCenter {
        screen: bar.screen
        service: bar.notifService
    }

    Workspaces {
        anchors.left: parent.left
        anchors.leftMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        output: bar.screen?.name ?? ""
    }

    CalendarPopup {
        id: calendar
        screen: bar.screen
    }

    Clock {
        id: clock
        anchors.centerIn: parent
        onClicked: calendar.open = !calendar.open
    }

    PhonePanel {
        id: phonePanel
        screen: bar.screen
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Tray {
            id: tray
            anchors.verticalCenter: parent.verticalCenter
            window: bar
            // Left of the clock with 24 px distance: half the bar minus half the clock, minus what sits to the right of the tray
            availableWidth: (bar.width - clock.width) / 2 - 24 - 5 - status.width - 3
                - (phoneButton.visible ? phoneButton.width + 3 : 0)
        }

        PhoneButton {
            id: phoneButton
            anchors.verticalCenter: parent.verticalCenter
            onClicked: m => {
                const x = phoneButton.mapToItem(null, phoneButton.width, 0).x;
                if (m.button === Qt.RightButton)
                    phonePanel.showMenu(x);
                else
                    phonePanel.toggle(x);
            }
        }

        // The bell is the first icon inside the status pill (same icon spacing); its own click
        // area opens the notification panel
        Status {
            id: status
            dnd: bar.notifService.dnd
            unread: bar.notifService.hasUnread
            onBellClicked: bar.notifService.toggleCenter(bar.screen?.name ?? "")
            onClicked: quickSettings.open = !quickSettings.open
        }
    }
}

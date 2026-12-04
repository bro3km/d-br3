import Quickshell.Services.SystemTray
import QtQuick

// System tray icons (nm-applet, ...), see TrayIcon.qml for the clicks. The bar only shows pinned apps
// (TrayPins.qml), as many as fit into availableWidth. All others, and pinned ones that don't fit, sit behind
// the "+N" pill (TrayMore.qml) in a grid (TrayOverflow.qml).
Row {
    id: root

    required property var window
    // Width the tray may take, set by the bar (space up to the clock)
    property real availableWidth: Infinity

    readonly property int cell: 24
    // Gap between the pill and the icons
    readonly property int gap: 4
    // Pinned apps that are running, in the order they were pinned
    // (every item lands in exactly one of the two lists, even when ids are shared)
    readonly property var pinned: {
        const ids = TrayPins.ids;
        return SystemTray.items.values.filter(i => ids.includes(i.id)).sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
    }
    readonly property var unpinned: SystemTray.items.values.filter(i => !TrayPins.ids.includes(i.id))
    // Number of pinned icons that fit in the bar next to the pill (the pill is only needed with hidden items)
    readonly property int shown: {
        const n = pinned.length;
        const u = unpinned.length;
        for (let k = n; k >= 0; k--) {
            const hidden = u + n - k;
            const need = (hidden > 0 ? more.widthFor(hidden) + (k > 0 ? gap : 0) : 0) + k * cell;
            if (need <= availableWidth)
                return k;
        }
        return 0;
    }

    // Closes the grid and the icon menu (the bar hides)
    function closePopups() {
        overflow.open = false;
        trayMenu.close();
    }

    spacing: 0
    // Not before the pins are read, else the pinned icons flash in the overflow
    visible: TrayPins.loaded && SystemTray.items.values.length > 0

    TrayMenu {
        id: trayMenu
        screen: root.window.screen
    }

    TrayOverflow {
        id: overflow
        screen: root.window.screen
        items: root.pinned.slice(root.shown).concat(root.unpinned)
        menu: trayMenu
    }

    TrayMore {
        id: more
        anchors.verticalCenter: parent.verticalCenter
        visible: count > 0
        count: root.pinned.length - root.shown + root.unpinned.length
        onClicked: {
            overflow.anchorX = more.mapToItem(null, more.width / 2, 0).x;
            overflow.open = !overflow.open;
        }
    }

    Item {
        visible: more.visible && root.shown > 0
        width: root.gap
        height: 1
    }

    Repeater {
        model: root.pinned.slice(0, root.shown)

        TrayIcon {
            menu: trayMenu
        }
    }
}

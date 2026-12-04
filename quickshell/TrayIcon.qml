import Quickshell.Services.SystemTray
import Quickshell.Widgets
import QtQuick

// One tray icon, in the bar (Tray.qml) and in the overflow grid (TrayOverflow.qml). Left click activates
// (opens the menu for menu-only items), middle click secondary-activates, right click opens the menu.
Pill {
    id: item

    required property SystemTrayItem modelData
    required property var menu

    // Wheel deltas are accumulated so that touchpad scrolling (steps < 120) still counts
    property real wheelX: 0
    property real wheelY: 0

    function showMenu() {
        menu.show(modelData.hasMenu ? modelData.menu : null, item.mapToItem(null, item.width, 0).x, modelData);
    }

    implicitHeight: Theme.barHeight - 6
    padding: 5
    onClicked: m => {
        if (m.button === Qt.RightButton) {
            showMenu();
        } else if (m.button === Qt.MiddleButton) {
            modelData.secondaryActivate();
        } else if (modelData.onlyMenu && modelData.hasMenu) {
            showMenu();
        } else {
            modelData.activate();
        }
    }
    onWheel: w => {
        wheelX += w.angleDelta.x;
        wheelY += w.angleDelta.y;
        const x = Math.trunc(wheelX / 120);
        const y = Math.trunc(wheelY / 120);
        wheelX -= x * 120;
        wheelY -= y * 120;
        if (y !== 0)
            modelData.scroll(y, false);
        if (x !== 0)
            modelData.scroll(x, true);
    }

    IconImage {
        anchors.verticalCenter: parent.verticalCenter
        source: item.modelData.icon
        implicitSize: 14
    }
}

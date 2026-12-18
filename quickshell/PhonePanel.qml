import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window

// Phone panel below the phone button (Bar.qml), data and actions from Phone.qml.
// "compact": the phone with its wallpaper, name, battery and the mirror button (scrcpy) with
// the connection switch. "full": plus a card with actions and the phone's notifications
// (swipe to dismiss, reply field for notifications that allow it).
// The right click menu (Open, Open full, Quit) is a card in the style of TrayMenu.qml.
Scope {
    id: root

    property var screen
    // "" (closed), "compact" or "full"
    property string mode: ""
    // Last open mode, so the panel keeps its look while it folds back (Reveal)
    property string shownMode: ""
    onModeChanged: if (mode !== "") shownMode = mode
    property bool menuOpen: false
    // Right edge of the phone button in bar coordinates, panel and menu are aligned to it
    property real anchorX: 0
    // Width of the phone button (PhoneButton.qml), for right clicks on it while the panel is open
    property real buttonWidth: 22
    // Clock for the notification ages, only ticks while the full panel is open
    property real now: Date.now()

    // Size factor of the panel (phone and full card), the design sizes are at 1 (1.3 x 85 %)
    readonly property real s: 1.1
    function px(v) {
        return Math.round(v * s);
    }
    readonly property int phoneWidth: px(150)
    readonly property int phoneHeight: px(326)
    readonly property int frame: px(2)
    // Screen: frame + gap
    readonly property int inset: frame + px(4)
    readonly property int screenWidth: phoneWidth - 2 * inset
    readonly property int screenHeight: phoneHeight - 2 * inset

    readonly property string wallpaper: Quickshell.env("HOME") + "/.local/state/quickshell/phone-wallpaper.jpg"

    function show(m, x) {
        anchorX = x;
        menuOpen = false;
        mode = m;
        // "Quit" stopped the daemon: opening starts it again (D-Bus activation)
        if (m !== "" && !Phone.daemon)
            Phone.start();
    }

    function toggle(x) {
        show(mode === "" ? "compact" : "", x);
    }

    function showMenu(x) {
        anchorX = x;
        mode = "";
        menuOpen = true;
    }

    function ago(t) {
        const min = Math.floor((now - t) / 60000);
        if (min < 1)
            return "now";
        if (min < 60)
            return min + " min";
        if (min < 1440)
            return Math.floor(min / 60) + " h";
        return Math.floor(min / 1440) + " d";
    }

    Timer {
        interval: 60000
        repeat: true
        triggeredOnStart: true
        running: root.mode === "full"
        onTriggered: root.now = Date.now()
    }

    // ------------------------------------------------ Menu
    LazyLoader {
        id: menuLoader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.menuOpen || keep

        PanelWindow {
            id: menuWindow

            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-phonemenu"

            // Click outside the menu (also on the bar, any button) closes it
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: root.menuOpen = false
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.menuOpen = false
            }

            Reveal {
                id: menuReveal
                x: Math.max(6, Math.min(menuWindow.width - width - 6, root.anchorX - width))
                y: Theme.barHeight + 6
                open: root.menuOpen
                onAliveChanged: menuLoader.keep = alive
            }

            Rectangle {
                parent: menuReveal.holder
                width: Theme.ps(170)
                height: menuList.implicitHeight + 6
                radius: Theme.radius
                color: Theme.surface

                // Swallow clicks so they don't close the menu
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Column {
                    id: menuList
                    anchors.fill: parent
                    anchors.margins: 3
                    spacing: 2

                    PhoneMenuItem {
                        icon: "phone"
                        label: "Open"
                        onClicked: root.show("compact", root.anchorX)
                    }
                    PhoneMenuItem {
                        icon: "phoneFull"
                        label: "Open full"
                        onClicked: root.show("full", root.anchorX)
                    }
                    Item {
                        width: parent.width
                        height: 5
                        Rectangle {
                            x: 4
                            y: 2
                            width: parent.width - 8
                            height: 1
                            color: Theme.line
                        }
                    }
                    PhoneMenuItem {
                        icon: "power"
                        label: "Quit (disconnect)"
                        textColor: Theme.critical
                        enabled: Phone.daemon
                        onClicked: {
                            root.menuOpen = false;
                            Phone.quit();
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------ Panel
    LazyLoader {
        id: panelLoader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.mode !== "" || keep

        PanelWindow {
            id: panelWindow

            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-phone"

            // Click outside the panel (also on the bar, any button) closes it; a right click on
            // the phone button (the window covers it) switches to the menu
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: m => {
                    if (m.button === Qt.RightButton && m.y < Theme.barHeight
                            && m.x >= root.anchorX - root.buttonWidth && m.x <= root.anchorX)
                        root.showMenu(root.anchorX);
                    else
                        root.mode = "";
                }
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.mode = ""
            }

            // No background of its own: the phone and the full card float side by side
            Reveal {
                id: panelReveal
                x: Math.max(6, Math.min(panelWindow.width - width - 6, root.anchorX - width))
                y: Theme.barHeight + 6
                open: root.mode !== ""
                onAliveChanged: panelLoader.keep = alive
            }

            Row {
                parent: panelReveal.holder
                spacing: root.px(8)

                // ---------------- Phone
                Item {
                    width: root.phoneWidth
                    height: root.phoneHeight

                    RectangularShadow {
                        anchors.fill: parent
                        radius: root.px(20)
                        offset.y: root.px(6)
                        blur: root.px(20)
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: root.px(20)
                        color: "#0d0d0d"
                        border.width: root.frame
                        border.color: Qt.rgba(1, 1, 1, 0.25)

                        // Swallow clicks so they don't close the panel
                        MouseArea { anchors.fill: parent }

                        ClippingRectangle {
                            anchors.fill: parent
                            anchors.margins: root.inset
                            radius: root.px(15)
                            // Dark area while the wallpaper is missing or loading
                            color: Theme.card

                            Image {
                                anchors.fill: parent
                                source: "file://" + root.wallpaper
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                                // Decoded at the shown size in device pixels (the original is
                                // 2160x4800); with both set, the crop mode scales to cover it
                                sourceSize.width: Math.ceil(root.screenWidth * Screen.devicePixelRatio)
                                sourceSize.height: Math.ceil(root.screenHeight * Screen.devicePixelRatio)
                                // Disconnected: greyed out
                                layer.enabled: !Phone.connected
                                layer.effect: MultiEffect {
                                    saturation: -1
                                    brightness: -0.35
                                }
                            }

                            // Name and battery
                            Item {
                                anchors.top: parent.top
                                anchors.topMargin: root.px(8)
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: root.px(14)
                                anchors.rightMargin: root.px(14)
                                height: root.px(14)
                                layer.enabled: true
                                layer.effect: MultiEffect {
                                    shadowEnabled: true
                                    shadowColor: Qt.rgba(0, 0, 0, 0.6)
                                    shadowVerticalOffset: 1
                                    shadowBlur: 0.2
                                }

                                PhoneText {
                                    anchors.left: parent.left
                                    anchors.right: battery.left
                                    anchors.rightMargin: root.px(6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Phone.name || "No phone"
                                    elide: Text.ElideRight
                                    font.pixelSize: root.px(11)
                                    font.weight: Font.DemiBold
                                }

                                Row {
                                    id: battery
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: root.px(4)
                                    visible: Phone.connected && Phone.charge >= 0

                                    PhoneText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Phone.charge + "%"
                                        font.pixelSize: root.px(11)
                                        font.weight: Font.DemiBold
                                    }

                                    // 26x14 view box at 16x9 (design size), fill bar 15 units wide at 100 %
                                    Shape {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.px(16)
                                        height: root.px(9)
                                        preferredRendererType: Shape.CurveRenderer

                                        ShapePath {
                                            scale: Qt.size(root.px(16) / 26, root.px(9) / 14)
                                            strokeColor: Theme.foreground
                                            strokeWidth: 1.2 * root.s
                                            fillColor: "transparent"
                                            PathSvg { path: "M3 1H20a2 2 0 0 1 2 2V11a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V3a2 2 0 0 1 2-2zM25 5v4" }
                                        }
                                        ShapePath {
                                            scale: Qt.size(root.px(16) / 26, root.px(9) / 14)
                                            strokeWidth: -1
                                            fillColor: Theme.foreground
                                            PathSvg { path: `M4 4h${Math.max(0, Math.min(100, Phone.charge)) * 0.15}v6H4z` }
                                        }
                                    }
                                }
                            }

                            // Mirror button and connection switch
                            Column {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: root.px(12)
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: root.px(6)

                                Rectangle {
                                    id: mirrorButton
                                    readonly property bool active: Phone.connected && !Phone.mirrorBusy
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: mirrorRow.implicitWidth + root.px(18)
                                    height: root.px(22)
                                    radius: root.px(5)
                                    color: mirrorMouse.containsMouse && active ? Qt.lighter(Theme.accent, 1.1) : Theme.accent
                                    opacity: active ? 1 : 0.4

                                    RectangularShadow {
                                        z: -1
                                        anchors.fill: parent
                                        radius: parent.radius
                                        offset.y: root.px(2)
                                        blur: root.px(8)
                                        color: Qt.rgba(0, 0, 0, 0.4)
                                    }

                                    Row {
                                        id: mirrorRow
                                        anchors.centerIn: parent
                                        spacing: root.px(4)

                                        LineIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: "playFill"
                                            size: root.px(9)
                                            color: Theme.accentFg
                                        }
                                        PhoneText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Mirror"
                                            color: Theme.accentFg
                                            font.pixelSize: root.px(11)
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    MouseArea {
                                        id: mirrorMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: mirrorButton.active
                                        onClicked: Phone.mirror()
                                    }
                                }

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: modes.implicitWidth + 2 * root.px(2)
                                    height: root.px(15) + 2 * root.px(2)
                                    radius: root.px(5)
                                    color: Qt.rgba(0, 0, 0, 0.55)

                                    Row {
                                        id: modes
                                        anchors.centerIn: parent
                                        spacing: 1

                                        Repeater {
                                            model: [
                                                { key: "wifi", label: "Wi-Fi" },
                                                { key: "auto", label: "Auto" },
                                                { key: "usb", label: "USB" }
                                            ]

                                            Rectangle {
                                                id: modeButton
                                                required property var modelData
                                                readonly property bool selected: Phone.mirrorMode === modelData.key
                                                width: modeLabel.implicitWidth + 2 * root.px(5)
                                                height: root.px(15)
                                                radius: root.px(3)
                                                color: selected ? Qt.rgba(1, 1, 1, 0.25)
                                                    : modeMouse.containsMouse ? Theme.hover : "transparent"

                                                PhoneText {
                                                    id: modeLabel
                                                    anchors.centerIn: parent
                                                    text: modeButton.modelData.label
                                                    font.pixelSize: root.px(9)
                                                    font.weight: modeButton.selected ? Font.DemiBold : Font.Normal
                                                }
                                                MouseArea {
                                                    id: modeMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: Phone.mirrorMode = modeButton.modelData.key
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------------- Actions and notifications
                Rectangle {
                    visible: root.shownMode === "full"
                    width: root.px(262)
                    height: full.implicitHeight + 2 * root.px(10)
                    radius: Theme.radius
                    color: Theme.surface

                    // Swallow clicks so they don't close the panel
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: full
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: root.px(10)
                        spacing: root.px(8)

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: root.px(6)
                            rowSpacing: root.px(6)
                            // Equal columns
                            uniformCellWidths: true

                            PhoneActionButton {
                                icon: "bell"
                                label: "Ring"
                                factor: root.s
                                enabled: Phone.connected
                                onClicked: Phone.ring()
                            }
                            PhoneActionButton {
                                icon: "upload"
                                label: "Send file"
                                factor: root.s
                                enabled: Phone.connected
                                onClicked: {
                                    // The file dialog would open below the panel
                                    root.mode = "";
                                    Phone.sendFile();
                                }
                            }
                            PhoneActionButton {
                                icon: "clipboard"
                                label: "Clipboard"
                                factor: root.s
                                enabled: Phone.connected
                                onClicked: Phone.sendClipboard()
                            }
                            PhoneActionButton {
                                icon: "ping"
                                label: "Ping"
                                factor: root.s
                                enabled: Phone.connected
                                onClicked: Phone.ping()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: root.px(2)
                            Layout.rightMargin: root.px(2)
                            Layout.topMargin: root.px(2)

                            PhoneText {
                                Layout.fillWidth: true
                                text: "Notifications"
                                color: Qt.rgba(1, 1, 1, 0.6)
                                font.pixelSize: root.px(12)
                                font.weight: Font.DemiBold
                            }
                            PhoneText {
                                visible: Phone.notifications.some(n => n.dismissable)
                                text: "Clear all"
                                color: clearMouse.containsMouse ? Theme.foreground : Qt.rgba(1, 1, 1, 0.6)
                                font.pixelSize: root.px(12)

                                MouseArea {
                                    id: clearMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: Phone.clearAll()
                                }
                            }
                        }

                        PhoneText {
                            visible: list.count === 0
                            Layout.leftMargin: root.px(2)
                            text: Phone.connected ? "No notifications" : "Phone not connected"
                            color: Theme.dimmed
                            font.pixelSize: root.px(12)
                        }

                        ListView {
                            id: list
                            Layout.fillWidth: true
                            // Limited to the space below the bar, longer lists scroll
                            Layout.preferredHeight: Math.min(contentHeight,
                                Math.max(120, panelWindow.height - Theme.barHeight - 6 - 2 * root.px(10) - y - 6))
                            visible: count > 0
                            spacing: root.px(8)
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            // Same id = same delegate, so a reply being typed survives updates
                            model: ScriptModel {
                                values: Phone.connected ? Phone.notifications : []
                                objectProp: "id"
                            }

                            delegate: Item {
                                id: note

                                required property var modelData

                                width: list.width
                                height: noteCard.height

                                function send() {
                                    Phone.reply(note.modelData.replyId, replyInput.text);
                                    replyInput.text = "";
                                }

                                Rectangle {
                                    id: noteCard
                                    width: parent.width
                                    height: noteColumn.implicitHeight + 2 * root.px(8)
                                    radius: Theme.radius
                                    color: Theme.card
                                    opacity: 1 - Math.min(1, Math.abs(x) / width)
                                    Behavior on x {
                                        enabled: !swipe.drag.active
                                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }

                                    // Swipe sideways to dismiss
                                    MouseArea {
                                        id: swipe
                                        anchors.fill: parent
                                        enabled: note.modelData.dismissable
                                        drag.target: noteCard
                                        drag.axis: Drag.XAxis
                                        drag.threshold: 8
                                        onReleased: {
                                            if (Math.abs(noteCard.x) > noteCard.width * 0.35) {
                                                noteCard.x = noteCard.x > 0 ? noteCard.width : -noteCard.width;
                                                Phone.dismiss(note.modelData.id);
                                            } else {
                                                noteCard.x = 0;
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        id: noteColumn
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.topMargin: root.px(8)
                                        anchors.leftMargin: root.px(10)
                                        anchors.rightMargin: root.px(10)
                                        spacing: root.px(5)

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: root.px(8)

                                            PhoneText {
                                                Layout.fillWidth: true
                                                text: note.modelData.title !== "" && note.modelData.title !== note.modelData.app
                                                    ? note.modelData.app + " · " + note.modelData.title
                                                    : note.modelData.app
                                                elide: Text.ElideRight
                                                font.pixelSize: root.px(13)
                                                font.weight: Font.DemiBold
                                            }
                                            PhoneText {
                                                text: root.ago(note.modelData.time)
                                                color: Theme.dimmed
                                                font.pixelSize: root.px(11)
                                            }
                                        }

                                        PhoneText {
                                            Layout.fillWidth: true
                                            visible: text !== ""
                                            text: note.modelData.text
                                            color: Qt.rgba(1, 1, 1, 0.8)
                                            font.pixelSize: root.px(12)
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 4
                                            elide: Text.ElideRight
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            visible: note.modelData.replyId !== ""
                                            spacing: root.px(6)

                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: root.px(26)
                                                radius: height / 2
                                                color: Theme.background
                                                border.color: replyInput.activeFocus ? Theme.accent : "#505050"

                                                TextInput {
                                                    id: replyInput
                                                    anchors.fill: parent
                                                    anchors.leftMargin: root.px(10)
                                                    anchors.rightMargin: root.px(10)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: Theme.foreground
                                                    font.family: Theme.font
                                                    font.pixelSize: root.px(12)
                                                    selectionColor: Theme.accent
                                                    selectedTextColor: Theme.accentFg
                                                    selectByMouse: true
                                                    clip: true
                                                    onAccepted: note.send()
                                                    Keys.onEscapePressed: root.mode = ""
                                                }
                                                PhoneText {
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: root.px(10)
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: replyInput.text === ""
                                                    text: "Reply …"
                                                    color: Theme.dimmed
                                                    font.pixelSize: root.px(12)
                                                }
                                            }

                                            Rectangle {
                                                implicitWidth: root.px(26)
                                                implicitHeight: root.px(26)
                                                radius: height / 2
                                                color: sendMouse.containsMouse ? Qt.lighter(Theme.accent, 1.1) : Theme.accent
                                                opacity: replyInput.text.trim() !== "" ? 1 : 0.4

                                                LineIcon {
                                                    anchors.centerIn: parent
                                                    name: "send"
                                                    size: root.px(14)
                                                    color: Theme.accentFg
                                                }
                                                MouseArea {
                                                    id: sendMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: note.send()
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
        }
    }
}

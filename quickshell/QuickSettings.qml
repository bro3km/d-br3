import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Quick settings, opens below the status pill on the right of the bar. Layout like the
// br3-dots control center: music, quick buttons, thin sliders, footer with battery, stay
// awake and power. Wi-Fi, Bluetooth, the power mode and VPN have their own page (click the button;
// right click = on/off, for the power mode: power saver on/off).
Scope {
    id: root

    property var screen
    property bool open: false
    // Shown page: "main", "wifi", "bluetooth", "power" or "vpn"
    property string page: "main"

    // Back to the main page only after the fold-back animation (Reveal, 150 ms), so the content stays
    onOpenChanged: if (open) resetTimer.stop(); else resetTimer.restart()

    Timer {
        id: resetTimer
        interval: 160
        onTriggered: { root.page = "main"; root.pskNetwork = null }
    }

    // Scan for networks/devices only while their page is open
    onPageChanged: {
        if (wifiDevice)
            wifiDevice.scannerEnabled = page === "wifi";
        if (adapter?.enabled)
            adapter.discovering = page === "bluetooth";
        pskNetwork = null;
    }

    // --- Audio ---
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool micMuted: source?.audio?.muted ?? false

    PwObjectTracker {
        objects: [root.sink, root.source]
    }

    // --- Wi-Fi ---
    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    // Lists are only built while the menu is open (one copy per bar, signal strengths change often)
    readonly property var wifiNetworks: !open ? [] : (wifiDevice?.networks.values ?? [])
        .filter(n => n.name !== "")
        .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))
    readonly property var activeWifi: wifiNetworks.find(n => n.connected) ?? null
    // Network that waits for its password
    property var pskNetwork: null

    // WPA-Enterprise (username + password, e.g. eduroam): Quickshell can only send a
    // single password, so a script sets the network up through nmcli
    // domain (required) lets the script check the server certificate's name
    function connectEap(ssid, user, password, domain) {
        if (eapProc.running) return;
        eapProc.password = password;
        eapProc.command = [Quickshell.shellDir + "/scripts/wifi-eap.sh", ssid, user, domain];
        eapProc.running = true;
    }

    Process {
        id: eapProc
        property string password
        stdinEnabled: true
        // Password goes over stdin, so it never shows up in the process list
        onStarted: { write(password + "\n"); password = "" }
    }

    // --- Wi-Fi throughput (read straight from sysfs while the menu is open) ---
    readonly property string wifiIface: /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(wifiDevice?.name ?? "") ? wifiDevice.name : ""
    readonly property bool measuring: open && page === "wifi" && Networking.wifiEnabled && wifiIface !== "" && activeWifi !== null
    // Bytes per second, -1 = no value yet
    property real rxRate: -1
    property real txRate: -1
    // Last counter reading (-1 = none)
    property real lastRx: -1
    property real lastTx: -1
    property real lastTime: 0

    // 1024 base, B/s and KB/s without decimals, MB/s with one; "–" for anything invalid
    function formatRate(bytesPerSec) {
        const b = Number(bytesPerSec);
        if (!isFinite(b) || b < 0)
            return "–";
        if (b < 1024)
            return Math.round(b) + " B/s";
        const kb = Math.round(b / 1024);
        if (kb < 1024)
            return kb + " KB/s";
        return (b / 1048576).toFixed(1) + " MB/s";
    }

    function rateText() {
        return "⇣ " + formatRate(rxRate) + "  ⇡ " + formatRate(txRate);
    }

    function resetRates() {
        rxRate = txRate = -1;
        lastRx = lastTx = -1;
    }

    onMeasuringChanged: resetRates()
    onWifiIfaceChanged: resetRates()

    function sampleRates() {
        rxFile.reload();
        txFile.reload();
        const rx = parseInt(rxFile.text());
        const tx = parseInt(txFile.text());
        const now = Date.now();
        if (isNaN(rx) || isNaN(tx)) {
            resetRates();
            return;
        }
        const dt = (now - lastTime) / 1000;
        // Counter reset or clock jump: skip this interval
        if (lastRx >= 0 && dt > 0 && rx >= lastRx && tx >= lastTx) {
            rxRate = (rx - lastRx) / dt;
            txRate = (tx - lastTx) / dt;
        } else {
            rxRate = txRate = -1;
        }
        lastRx = rx;
        lastTx = tx;
        lastTime = now;
    }

    FileView {
        id: rxFile
        path: root.wifiIface ? "/sys/class/net/" + root.wifiIface + "/statistics/rx_bytes" : ""
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: txFile
        path: root.wifiIface ? "/sys/class/net/" + root.wifiIface + "/statistics/tx_bytes" : ""
        blockLoading: true
        printErrors: false
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.measuring
        triggeredOnStart: true
        onTriggered: root.sampleRates()
    }

    // --- Bluetooth ---
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: adapter?.enabled ?? false
    readonly property var btDevices: !open ? [] : (adapter?.devices.values ?? [])
        .filter(d => d.deviceName !== "")
        .sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name))
    readonly property var btConnected: btDevices.filter(d => d.connected)

    function deviceIcon(icon) {
        if (icon.startsWith("audio-head")) return "headphones";
        if (icon.startsWith("audio")) return "speaker";
        if (icon.startsWith("input-keyboard")) return "keyboard";
        if (icon.startsWith("input-mouse")) return "mouse";
        if (icon.startsWith("phone")) return "phone";
        if (icon.startsWith("computer")) return "laptop";
        return "bluetooth";
    }

    // --- VPN (NetworkManager and FortiClient, read only while the menu is open) ---
    Vpn {
        id: vpn
        watching: root.open
        // FortiClient login runs in its own GUI
        onCloseRequested: root.open = false
    }

    // --- Power mode (power-profiles-daemon) ---
    readonly property var profiles: [
        { profile: PowerProfile.PowerSaver, icon: "powerSaver", name: "Power saver", info: "Reduced performance, longer battery life" },
        { profile: PowerProfile.Balanced, icon: "balanced", name: "Balanced", info: "Standard performance and power use" },
        { profile: PowerProfile.Performance, icon: "performance", name: "Performance", info: "High performance, more power use" }
    ]
    readonly property var currentProfile: profiles.find(p => p.profile === PowerProfiles.profile) ?? profiles[1]

    // --- Battery ---
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery?.isLaptopBattery ?? false
    readonly property int percent: Math.round((battery?.percentage ?? 0) * 100)
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
        || battery?.state === UPowerDeviceState.FullyCharged
        || battery?.state === UPowerDeviceState.PendingCharge
    property bool showEta: false
    // Remaining time as "7 h 54 min left" / "full in 1 h 05 min"; 0 = UPower still estimating
    readonly property string etaText: {
        const state = battery?.state;
        if (state === UPowerDeviceState.FullyCharged)
            return "fully charged";
        if (state === UPowerDeviceState.Empty)
            return "empty";
        const charging = state === UPowerDeviceState.Charging;
        if (!charging && state !== UPowerDeviceState.Discharging
                && state !== UPowerDeviceState.PendingDischarge)
            return "on AC";
        const secs = (charging ? battery?.timeToFull : battery?.timeToEmpty) ?? 0;
        if (!(secs > 0))
            return "estimating…";
        const mins = Math.max(1, Math.round(secs / 60));
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        const t = h > 0 ? h + " h " + String(m).padStart(2, "0") + " min" : m + " min";
        return charging ? "full in " + t : t + " left";
    }

    LazyLoader {
        id: loader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.open || keep

        PanelWindow {
            screen: root.screen
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-quicksettings"

            // Click outside the menu (also on the bar) closes it
            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: root.page === "main" ? root.open = false : root.page = "main"
            }

            Reveal {
                id: reveal
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Theme.barHeight + 6
                anchors.rightMargin: 6
                open: root.open
                onAliveChanged: loader.keep = alive
            }

            Rectangle {
                parent: reveal.holder
                width: Theme.ps(400)
                height: content.implicitHeight + 27
                radius: Theme.radius
                color: "#000000"
                clip: true

                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the menu
                MouseArea { anchors.fill: parent }

                Item {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.ps(16)
                    implicitHeight: root.page === "wifi" ? wifiPage.implicitHeight
                        : root.page === "bluetooth" ? btPage.implicitHeight
                        : root.page === "power" ? powerPage.implicitHeight
                        : root.page === "vpn" ? vpnPage.implicitHeight
                        : mainPage.implicitHeight

                    // ------------------------------------------------ Main page
                    ColumnLayout {
                        id: mainPage
                        width: parent.width
                        visible: root.page === "main"
                        spacing: Theme.ps(14)

                        MediaCard {
                            Layout.fillWidth: true
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 7
                            rowSpacing: 7

                            QuickButton {
                                visible: root.wifiDevice !== null
                                icon: !Networking.wifiEnabled ? "wifiOff" : "wifi"
                                iconStrength: root.activeWifi ? root.activeWifi.signalStrength : -1
                                label: !Networking.wifiEnabled ? "Off"
                                    : root.activeWifi ? root.activeWifi.name : "Wi-Fi"
                                on: root.activeWifi !== null
                                onClicked: {
                                    if (!Networking.wifiEnabled)
                                        Networking.wifiEnabled = true;
                                    root.page = "wifi";
                                }
                                onRightClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                            }

                            QuickButton {
                                visible: root.adapter !== null
                                icon: !root.btOn ? "bluetoothOff"
                                    : root.btConnected.length > 0 ? "bluetoothConnected"
                                    : "bluetooth"
                                label: !root.btOn ? "Off"
                                    : root.btConnected.length === 1 ? root.btConnected[0].name
                                    : root.btConnected.length > 1 ? root.btConnected.length + " devices"
                                    : "Bluetooth"
                                on: root.btConnected.length > 0
                                onClicked: {
                                    if (!root.btOn)
                                        root.adapter.enabled = true;
                                    root.page = "bluetooth";
                                }
                                onRightClicked: root.adapter.enabled = !root.btOn
                            }

                            QuickButton {
                                visible: root.source !== null
                                icon: root.micMuted ? "micOff" : "mic"
                                label: root.micMuted ? "Mic off" : "Mic"
                                on: !root.micMuted
                                onClicked: if (root.source?.audio) root.source.audio.muted = !root.micMuted
                            }

                            QuickButton {
                                icon: root.currentProfile.icon
                                label: root.currentProfile.name
                                on: PowerProfiles.profile !== PowerProfile.Balanced
                                onClicked: root.page = "power"
                                onRightClicked: PowerProfiles.profile = PowerProfiles.profile === PowerProfile.PowerSaver
                                    ? PowerProfile.Balanced : PowerProfile.PowerSaver
                            }

                            QuickButton {
                                icon: "keyboard"
                                label: Niri.layoutShort || "Keyboard"
                                onClicked: Niri.switchLayout()
                            }

                            QuickButton {
                                // Text only, on/off is shown by the colour
                                label: "VPN"
                                on: vpn.activeConnections.length > 0
                                onClicked: root.page = "vpn"
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 2
                            spacing: 9

                            QuickSlider {
                                Layout.fillWidth: true
                                icon: root.muted || root.volume <= 0 ? "volMute" : "vol"
                                iconLevel: Math.min(2, Math.floor(root.volume * 3))
                                value: root.volume
                                dimmed: root.muted
                                onMoved: v => {
                                    if (!root.sink?.audio)
                                        return;
                                    root.sink.audio.muted = false;
                                    root.sink.audio.volume = v;
                                }
                                onIconClicked: if (root.sink?.audio) root.sink.audio.muted = !root.sink.audio.muted
                            }

                            QuickSlider {
                                Layout.fillWidth: true
                                visible: Brightness.available
                                icon: "brightness"
                                iconLevel: Math.min(2, Math.floor(Brightness.value * 3))
                                value: Brightness.value
                                onMoved: v => Brightness.set(v)
                            }
                        }

                        // Footer: battery, stay awake, power
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            // Battery icon; click toggles the remaining-time text
                            Item {
                                visible: root.hasBattery
                                Layout.leftMargin: 5
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: batteryRow.implicitWidth
                                implicitHeight: Math.max(batteryRow.implicitHeight, Theme.ps(28))

                                RowLayout {
                                    id: batteryRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 7

                                    LineIcon {
                                        Layout.alignment: Qt.AlignVCenter
                                        name: "battery"
                                        level: root.percent
                                        charging: root.charging
                                    }
                                    Text {
                                        visible: root.showEta
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.etaText
                                        color: Theme.dimmed
                                        font.family: Theme.font
                                        font.pixelSize: Theme.popupFontSize
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.showEta = !root.showEta
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // Stay awake on/off (StayAwake.qml): no idle lock, screens stay on.
                            // On = accent colour, like the quick buttons
                            RoundButton {
                                id: stayAwake
                                icon: "coffee"
                                tint: StayAwake.on ? Theme.accent : Theme.foreground
                                color: StayAwake.on
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, stayAwake.hovered ? 0.3 : 0.2)
                                    : stayAwake.hovered ? Theme.hover : "transparent"
                                onClicked: StayAwake.on = !StayAwake.on
                            }
                            RoundButton {
                                icon: "power"
                                tint: Theme.critical
                                onClicked: {
                                    root.open = false;
                                    Quickshell.execDetached([Quickshell.shellDir + "/scripts/power-menu.sh"]);
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ Wi-Fi page
                    ColumnLayout {
                        id: wifiPage
                        width: parent.width
                        visible: root.page === "wifi"
                        spacing: 10

                        PageHeader {
                            title: "Wi-Fi"
                            onBack: root.page = "main"
                            active: Networking.wifiEnabled
                            searching: root.wifiDevice?.scannerEnabled ?? false
                            onSearch: if (root.wifiDevice) root.wifiDevice.scannerEnabled = !root.wifiDevice.scannerEnabled
                            onToggled: v => Networking.wifiEnabled = v
                        }

                        Flickable {
                            Layout.fillWidth: true
                            implicitHeight: Math.min(Theme.ps(340), contentHeight)
                            contentHeight: wifiList.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: wifiList
                                width: parent.width
                                spacing: 5

                                Repeater {
                                    model: Networking.wifiEnabled ? root.wifiNetworks : []

                                    Column {
                                        id: net
                                        required property var modelData
                                        readonly property bool secure: modelData.security !== WifiSecurityType.Open
                                        readonly property bool askPsk: root.pskNetwork === modelData
                                        // Needs a username as well (uni/company Wi-Fi)
                                        readonly property bool enterprise: modelData.security === WifiSecurityType.Wpa2Eap
                                            || modelData.security === WifiSecurityType.WpaEap

                                        width: wifiList.width
                                        spacing: 5

                                        QuickDeviceItem {
                                            icon: net.secure && !net.modelData.known ? "lock" : "wifi"
                                            iconStrength: net.modelData.signalStrength
                                            title: net.modelData.name
                                            subtitle: net.modelData.stateChanging ? "Connecting…"
                                                : net.modelData.connected ? "Connected · " + root.rateText()
                                                : net.modelData.known ? "Saved · " + Math.round(net.modelData.signalStrength * 100) + "%"
                                                : Math.round(net.modelData.signalStrength * 100) + "%"
                                            active: net.modelData.connected
                                            busy: net.modelData.stateChanging
                                            onClicked: {
                                                if (net.modelData.connected)
                                                    net.modelData.disconnect();
                                                else if (net.modelData.known || !net.secure)
                                                    net.modelData.connect();
                                                else
                                                    root.pskNetwork = net.askPsk ? null : net.modelData;
                                            }
                                            onRightClicked: if (net.modelData.known) net.modelData.forget()
                                        }

                                        // Login for new secured networks: just the password, or
                                        // username + password for WPA-Enterprise
                                        ColumnLayout {
                                            id: login
                                            visible: net.askPsk
                                            width: parent.width
                                            spacing: 7

                                            function submit() {
                                                // The domain is required (wifi-eap.sh): without it, go there instead
                                                if (net.enterprise && domain.text.trim() === "") {
                                                    domain.forceActiveFocus();
                                                    return;
                                                }
                                                if (net.enterprise)
                                                    root.connectEap(net.modelData.name, user.text, psk.text, domain.text.trim());
                                                else
                                                    net.modelData.connectWithPsk(psk.text);
                                                root.pskNetwork = null;
                                            }

                                            Rectangle {
                                                visible: net.enterprise
                                                Layout.fillWidth: true
                                                implicitHeight: Theme.ps(40)
                                                radius: Theme.radius
                                                color: Qt.rgba(1, 1, 1, 0.05)
                                                border.color: user.activeFocus ? Theme.accent : "#505050"

                                                TextInput {
                                                    id: user
                                                    anchors.fill: parent
                                                    anchors.leftMargin: Theme.ps(14)
                                                    anchors.rightMargin: Theme.ps(14)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: Theme.foreground
                                                    font.family: Theme.font
                                                    font.pixelSize: Theme.popupFontSize
                                                    selectionColor: Theme.accent
                                                    selectedTextColor: Theme.accentFg
                                                    clip: true
                                                    KeyNavigation.tab: domain
                                                    onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
                                                    onAccepted: domain.forceActiveFocus()
                                                    Keys.onEscapePressed: root.pskNetwork = null
                                                }
                                                Label {
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: Theme.ps(14)
                                                    visible: user.text === ""
                                                    text: "Username"
                                                    color: Theme.dimmed
                                                }
                                            }

                                            // Required: checks the server certificate's name (e.g. eduroam: your uni's domain)
                                            Rectangle {
                                                visible: net.enterprise
                                                Layout.fillWidth: true
                                                implicitHeight: Theme.ps(40)
                                                radius: Theme.radius
                                                color: Qt.rgba(1, 1, 1, 0.05)
                                                border.color: domain.activeFocus ? Theme.accent : "#505050"

                                                TextInput {
                                                    id: domain
                                                    anchors.fill: parent
                                                    anchors.leftMargin: Theme.ps(14)
                                                    anchors.rightMargin: Theme.ps(14)
                                                    verticalAlignment: TextInput.AlignVCenter
                                                    color: Theme.foreground
                                                    font.family: Theme.font
                                                    font.pixelSize: Theme.popupFontSize
                                                    selectionColor: Theme.accent
                                                    selectedTextColor: Theme.accentFg
                                                    clip: true
                                                    KeyNavigation.tab: psk
                                                    onVisibleChanged: if (visible) text = ""
                                                    onAccepted: psk.forceActiveFocus()
                                                    Keys.onEscapePressed: root.pskNetwork = null
                                                }
                                                Label {
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: Theme.ps(14)
                                                    visible: domain.text === ""
                                                    text: "Domain (server check, required)"
                                                    color: Theme.dimmed
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 7

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: Theme.ps(40)
                                                    radius: Theme.radius
                                                    color: Qt.rgba(1, 1, 1, 0.05)
                                                    border.color: psk.activeFocus ? Theme.accent : "#505050"

                                                    TextInput {
                                                        id: psk
                                                        anchors.fill: parent
                                                        anchors.leftMargin: Theme.ps(14)
                                                        anchors.rightMargin: Theme.ps(14)
                                                        verticalAlignment: TextInput.AlignVCenter
                                                        color: Theme.foreground
                                                        font.family: Theme.font
                                                        font.pixelSize: Theme.popupFontSize
                                                        echoMode: TextInput.Password
                                                        selectionColor: Theme.accent
                                                        selectedTextColor: Theme.accentFg
                                                        clip: true
                                                        onVisibleChanged: if (visible) { text = ""; if (!net.enterprise) forceActiveFocus() }
                                                        onAccepted: login.submit()
                                                        Keys.onEscapePressed: root.pskNetwork = null
                                                    }
                                                    Label {
                                                        anchors.left: parent.left
                                                        anchors.leftMargin: Theme.ps(14)
                                                        visible: psk.text === ""
                                                        text: "Password"
                                                        color: Theme.dimmed
                                                    }
                                                }

                                                Pill {
                                                    implicitHeight: Theme.ps(40)
                                                    radius: Theme.radius
                                                    padding: Theme.ps(16)
                                                    color: hovered ? Qt.lighter(Theme.accent, 1.1) : Theme.accent
                                                    onClicked: login.submit()
                                                    Label { text: "Connect"; color: Theme.accentFg; font.weight: Font.Bold }
                                                }
                                            }
                                        }
                                    }
                                }

                                Label {
                                    visible: Networking.wifiEnabled && root.wifiNetworks.length === 0
                                    leftPadding: 5
                                    height: Theme.ps(36)
                                    verticalAlignment: Text.AlignVCenter
                                    anchors.verticalCenter: undefined
                                    text: "Searching networks…"
                                    color: Theme.dimmed
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ Power mode page
                    ColumnLayout {
                        id: powerPage
                        width: parent.width
                        visible: root.page === "power"
                        spacing: 10

                        PageHeader {
                            title: "Power mode"
                            switchable: false
                            onBack: root.page = "main"
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: 5

                            Repeater {
                                model: root.profiles

                                QuickDeviceItem {
                                    required property var modelData
                                    // Performance only where the hardware has it
                                    visible: modelData.profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
                                    icon: modelData.icon
                                    title: modelData.name
                                    // Performance can be held back (e.g. laptop on the lap, too hot)
                                    subtitle: modelData.profile === PowerProfile.Performance
                                        && PowerProfiles.degradationReason !== PerformanceDegradationReason.None
                                        ? "Limited: " + PerformanceDegradationReason.toString(PowerProfiles.degradationReason)
                                        : modelData.info
                                    active: PowerProfiles.profile === modelData.profile
                                    onClicked: PowerProfiles.profile = modelData.profile
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ VPN page
                    ColumnLayout {
                        id: vpnPage
                        width: parent.width
                        visible: root.page === "vpn"
                        spacing: 10

                        PageHeader {
                            title: "VPN"
                            switchable: false
                            onBack: root.page = "main"
                        }

                        Flickable {
                            Layout.fillWidth: true
                            implicitHeight: Math.min(Theme.ps(340), contentHeight)
                            contentHeight: vpnList.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: vpnList
                                width: parent.width
                                spacing: 5

                                Repeater {
                                    model: vpn.all

                                    QuickDeviceItem {
                                        required property var modelData
                                        readonly property bool forti: modelData.type === "forticlient"
                                        readonly property string action: forti ? (vpn.fortiBusy ? "down" : "")
                                            : vpn.pending[modelData.uuid] ?? ""
                                        readonly property bool failed: forti ? vpn.fortiFailed : vpn.failed[modelData.uuid] === true

                                        title: modelData.name
                                        subtitle: (failed ? "Failed"
                                            : action === "up" || modelData.state === "activating" ? "Connecting…"
                                            : action === "down" || modelData.state === "deactivating" ? "Disconnecting…"
                                            : modelData.state === "activated" ? "Connected"
                                            : "Disconnected") + (forti ? " · FortiClient" : "")
                                        active: modelData.state === "activated"
                                        busy: action !== "" || modelData.state === "activating" || modelData.state === "deactivating"
                                        onClicked: forti ? vpn.fortiToggle(modelData.name) : vpn.toggle(modelData.uuid)
                                    }
                                }

                                Label {
                                    visible: vpn.loaded && vpn.all.length === 0
                                    leftPadding: 5
                                    height: Theme.ps(36)
                                    verticalAlignment: Text.AlignVCenter
                                    anchors.verticalCenter: undefined
                                    text: vpn.listFailed ? "Could not read VPN connections" : "No VPN connections"
                                    color: Theme.dimmed
                                }
                            }
                        }
                    }

                    // ------------------------------------------------ Bluetooth page
                    ColumnLayout {
                        id: btPage
                        width: parent.width
                        visible: root.page === "bluetooth"
                        spacing: 10

                        PageHeader {
                            title: "Bluetooth"
                            onBack: root.page = "main"
                            active: root.btOn
                            searching: root.adapter?.discovering ?? false
                            onSearch: if (root.adapter) root.adapter.discovering = !root.adapter.discovering
                            onToggled: v => { if (root.adapter) root.adapter.enabled = v }
                        }

                        Label {
                            visible: root.btOn
                            Layout.leftMargin: 5
                            anchors.verticalCenter: undefined
                            text: "Right-click a paired device to remove it"
                            color: Theme.dimmed
                            font.pixelSize: 10
                        }

                        Flickable {
                            Layout.fillWidth: true
                            implicitHeight: Math.min(Theme.ps(340), contentHeight)
                            contentHeight: btList.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: btList
                                width: parent.width
                                spacing: 5

                                Repeater {
                                    model: root.btOn ? root.btDevices : []

                                    QuickDeviceItem {
                                        id: dev
                                        required property var modelData
                                        // Connect right after pairing that was started here
                                        property bool connectAfterPair: false

                                        icon: root.deviceIcon(modelData.icon)
                                        title: modelData.name
                                        subtitle: modelData.pairing ? "Pairing…"
                                            : modelData.state === BluetoothDeviceState.Connecting ? "Connecting…"
                                            : modelData.state === BluetoothDeviceState.Disconnecting ? "Disconnecting…"
                                            : modelData.connected
                                                ? (modelData.batteryAvailable ? "Connected · " + Math.round(modelData.battery * 100) + "%" : "Connected")
                                            : modelData.paired ? "Paired" : "Not paired"
                                        active: modelData.connected
                                        busy: modelData.pairing
                                            || modelData.state === BluetoothDeviceState.Connecting
                                            || modelData.state === BluetoothDeviceState.Disconnecting
                                        onRightClicked: if (modelData.paired) modelData.forget()
                                        onClicked: {
                                            if (modelData.connected) {
                                                modelData.disconnect();
                                            } else if (modelData.paired) {
                                                modelData.connect();
                                            } else {
                                                connectAfterPair = true;
                                                // Without pairable BlueZ pairs without saving the bond,
                                                // and the device is forgotten after it disconnects
                                                root.adapter.pairable = true;
                                                modelData.trusted = true;
                                                modelData.pair();
                                            }
                                        }

                                        Connections {
                                            target: dev.modelData
                                            function onPairedChanged() {
                                                if (dev.connectAfterPair && dev.modelData.paired) {
                                                    dev.connectAfterPair = false;
                                                    dev.modelData.connect();
                                                }
                                            }
                                        }
                                    }
                                }

                                Label {
                                    visible: root.btOn && root.btDevices.length === 0
                                    leftPadding: 5
                                    height: Theme.ps(36)
                                    verticalAlignment: Text.AlignVCenter
                                    anchors.verticalCenter: undefined
                                    text: "Searching devices…"
                                    color: Theme.dimmed
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

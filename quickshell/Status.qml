import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import QtQuick

// Right-hand pill with network, volume, battery and power, like GNOME's system menu button.
// A click opens the quick settings (Bar.qml).
Pill {
    id: root

    implicitHeight: Theme.barHeight - 6
    padding: 10
    rowSpacing: 5

    // Bell (first icon, own click area for the notification panel): state from Bar.qml
    property bool dnd: false
    property bool unread: false
    signal bellClicked

    // The hover area is drawn below, without the bell (which has its own circle)
    color: "transparent"
    Rectangle {
        parent: root
        z: -1
        x: root.padding + bell.width + 3 + (cup.visible ? root.rowSpacing + cup.width : 0)
        width: root.width - x
        height: root.height
        radius: height / 2
        color: Theme.hover
        opacity: root.hovered && !bell.hovered && !cup.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    NotificationBell {
        id: bell
        anchors.verticalCenter: parent.verticalCenter
        dnd: root.dnd
        unread: root.unread
        reach: root.padding
        onClicked: root.bellClicked()
    }

    // Stay-awake cup (only while on), own click area: switches it off
    StayAwakeIcon {
        id: cup
        anchors.verticalCenter: parent.verticalCenter
    }

    // --- Network ---
    readonly property var netDevice: Networking.devices.values.find(d => d.connected) ?? null
    readonly property string netKind: !netDevice ? "none"
        : netDevice.type === DeviceType.Wifi ? "wifi"
        : "ethernet"

    // Signal of the connected Wi-Fi network (stages 1-4)
    readonly property var activeWifi: netKind === "wifi" ? (netDevice.networks?.values ?? []).find(n => n.connected) ?? null : null

    // --- Bluetooth headphones (shown while connected, like on Nothing phones) ---
    readonly property var headphones: !(Bluetooth.defaultAdapter?.enabled ?? false) ? null
        : (Bluetooth.defaultAdapter?.devices.values ?? []).find(d => d.connected && d.icon.startsWith("audio-head")) ?? null

    // --- Audio ---
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool volumeMuted: muted || volume <= 0
    readonly property int volumeLevel: Math.min(2, Math.floor(volume * 3))

    PwObjectTracker {
        objects: [root.sink]
    }

    // --- Battery ---
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery?.isLaptopBattery ?? false
    readonly property int percent: Math.round((battery?.percentage ?? 0) * 100)
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
        || battery?.state === UPowerDeviceState.FullyCharged
        || battery?.state === UPowerDeviceState.PendingCharge
    readonly property color batteryColor: charging ? Theme.foreground
        : percent <= 10 ? Theme.critical
        : percent <= 20 ? Theme.warning
        : Theme.foreground

    // Scroll anywhere on the pill to change the volume (like GNOME).
    onWheel: w => {
        if (!sink?.audio)
            return;
        const step = w.angleDelta.y > 0 ? 0.05 : -0.05;
        sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + step));
    }

    LineIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.barFontSize + 2
        name: root.netKind === "wifi" ? "wifi" : root.netKind === "none" ? "wifiNone" : "ethernet"
        strength: root.activeWifi ? root.activeWifi.signalStrength : -1
    }

    LineIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.barFontSize + 2
        visible: root.headphones !== null
        name: "headphones"
    }

    LineIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.barFontSize + 2
        name: root.volumeMuted ? "volMute" : "vol"
        level: root.volumeLevel
    }

    LineIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.barFontSize + 2
        visible: root.hasBattery
        name: "battery"
        level: root.percent
        charging: root.charging
        color: root.batteryColor
    }

    LineIcon {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.barFontSize + 2
        name: "power"
    }
}

import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import QtQuick

// On-screen display at the bottom: shows a bar when volume or brightness changes.
// Volume comes from Pipewire, brightness from Brightness.qml, keyboard backlight from KbdBacklight.qml.
Scope {
    id: root

    property string kind: "volume"
    property real value: 0
    property bool shown: false
    // Ignore the changes while everything loads, so the OSD doesn't pop up at startup
    property bool ready: false

    // --- Audio ---
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real volume: sink?.audio?.volume ?? 0

    PwObjectTracker {
        objects: [root.sink]
    }

    onVolumeChanged: show("volume", volume)
    onMutedChanged: show("volume", volume)
    onSinkChanged: { ready = false; startup.restart() }

    // --- Microphone (no value: icon and text, like do not disturb below) ---
    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool micMuted: source?.audio?.muted ?? false

    PwObjectTracker {
        objects: [root.source]
    }

    onMicMutedChanged: show("mic", 0)
    onSourceChanged: { ready = false; startup.restart() }

    // --- Do not disturb (no value: icon and text instead of the bar) ---
    // The notification service (Notifications.qml), set by shell.qml
    property var notifService: null
    readonly property bool dnd: notifService?.dnd ?? false

    onDndChanged: show("dnd", 0)

    // --- Brightness ---
    Connections {
        target: Brightness
        function onValueChanged() { root.show("brightness", Brightness.value) }
    }

    // --- Keyboard backlight ---
    Connections {
        target: KbdBacklight
        function onValueChanged() { root.show("kbd", KbdBacklight.value) }
    }

    // Stage name from the raw level; other maxima map by ratio (max 3: Low, Medium, High)
    function kbdStage() {
        const raw = KbdBacklight.raw;
        const max = KbdBacklight.max;
        if (raw <= 0)
            return "Off";
        if (max <= 1)
            return "On";
        const r = raw / max;
        return r >= 1 ? "High" : r > 0.5 ? "Medium" : "Low";
    }

    function show(k, v) {
        if (!ready)
            return;
        kind = k;
        value = Math.max(0, Math.min(1, v));
        shown = true;
        hideTimer.restart();
    }

    Timer {
        id: startup
        running: true
        interval: 1500
        onTriggered: root.ready = true
    }

    Timer {
        id: hideTimer
        interval: 1500
        onTriggered: root.shown = false
    }

    readonly property string icon: kind === "mic" ? (micMuted ? "micOff" : "mic")
        : kind === "dnd" ? (dnd ? "bellOff" : "bell")
        : kind === "brightness" ? "brightness"
        : kind === "kbd" ? "keyboard"
        : muted || value <= 0 ? "volMute"
        : "vol"

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            // Only on the focused screen (niri focuses the screen the mouse is on), so a
            // duplicated screen (wl-mirror) doesn't show its own OSD on top of the mirrored one
            readonly property bool active: root.shown
                && (Niri.focusedOutput === "" || modelData.name === Niri.focusedOutput)

            anchors.bottom: true
            margins.bottom: Theme.os(56)
            // Microphone and do not disturb: only the icon, so a circle in OSD height
            // Keyboard backlight: icon and stage name, fitted to the content
            implicitWidth: root.kind === "mic" || root.kind === "dnd" ? Theme.os(56)
                : root.kind === "kbd" ? Theme.os(20 + 22 + 14 + 20) + widest.implicitWidth
                : Theme.os(320)
            implicitHeight: Theme.os(56)
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-osd"
            // Clicks go through to the windows below
            mask: Region {}

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: "#000000"

                opacity: win.active ? 1 : 0
                anchors.topMargin: win.active ? 0 : 12
                anchors.bottomMargin: win.active ? 0 : -12
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on anchors.topMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on anchors.bottomMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                LineIcon {
                    id: icon
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    // Microphone and do not disturb show the icon alone, in the middle
                    anchors.leftMargin: root.kind === "mic" || root.kind === "dnd" ? (parent.width - width) / 2 : Theme.os(20)
                    width: Theme.os(22)
                    name: root.icon
                    level: Math.min(2, Math.floor(root.value * 3))
                    size: Theme.os(20)
                    color: root.kind === "volume" && root.muted || root.kind === "kbd" && root.value <= 0 ? Theme.dimmed : Theme.foreground
                }

                Rectangle {
                    visible: root.kind !== "dnd" && root.kind !== "mic" && root.kind !== "kbd"
                    anchors.left: icon.right
                    anchors.leftMargin: Theme.os(14)
                    anchors.right: percent.left
                    anchors.rightMargin: Theme.os(14)
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.os(5)
                    radius: height / 2
                    color: Theme.hover

                    Rectangle {
                        width: parent.width * root.value
                        height: parent.height
                        radius: parent.radius
                        color: root.kind === "volume" && root.muted ? Theme.dimmed : Theme.foreground
                        Behavior on width { NumberAnimation { duration: 100 } }
                    }
                }

                Label {
                    id: percent
                    visible: root.kind !== "dnd" && root.kind !== "mic"
                    // Keyboard backlight: stage name right next to the icon, no bar
                    anchors.left: root.kind === "kbd" ? icon.right : undefined
                    anchors.leftMargin: Theme.os(14)
                    anchors.right: root.kind === "kbd" ? undefined : parent.right
                    anchors.rightMargin: Theme.os(20)
                    width: root.kind === "kbd" ? widest.implicitWidth : Theme.os(38)
                    font.pixelSize: Theme.os(14)
                    horizontalAlignment: root.kind === "kbd" ? Text.AlignLeft : Text.AlignRight
                    text: root.kind === "kbd" ? root.kbdStage() : Math.round(root.value * 100) + "%"
                }

                // Width of the longest stage name, sizes the keyboard backlight pill
                Label {
                    id: widest
                    visible: false
                    text: "Medium"
                    font.pixelSize: Theme.os(14)
                }
            }
        }
    }
}

pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Screen brightness of the first backlight in /sys, as 0..1.
// Reads the file directly (also notices brightnessctl from the keys), sets it with brightnessctl.
Singleton {
    id: root

    property string backlight: ""
    readonly property bool available: backlight !== ""
    property real max: 1
    property real value: 0
    // Last value read from /sys; the files load in any order, so value is computed from both
    property real raw: 0

    // Set the brightness; drags are combined, so brightnessctl doesn't run for every pixel
    function set(v) {
        pending = Math.max(0.01, Math.min(1, v));
        value = pending;
        if (!throttle.running)
            throttle.start();
    }

    property real pending: 0

    Timer {
        id: throttle
        interval: 40
        onTriggered: Quickshell.execDetached(["brightnessctl", "-q", "--class=backlight", "set", Math.round(root.pending * 100) + "%"])
    }

    Process {
        running: true
        command: ["sh", "-c", "ls -d /sys/class/backlight/* | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: root.backlight = text.trim()
        }
    }

    FileView {
        path: root.available ? root.backlight + "/max_brightness" : ""
        onLoaded: {
            root.max = Math.max(1, parseInt(text()));
            root.value = root.raw / root.max;
        }
    }

    FileView {
        path: root.available ? root.backlight + "/brightness" : ""
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.raw = parseInt(text());
            root.value = root.raw / root.max;
        }
    }
}

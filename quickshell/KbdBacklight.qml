pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Keyboard backlight of the first *kbd_backlight* LED in /sys, as 0..1 (read only).
// The F4 key changes the level in the kernel (asus-wmi), which only notifies
// brightness_hw_changed, so both files are watched and the level is read from brightness.
Singleton {
    id: root

    property string led: ""
    readonly property bool available: led !== ""
    property real max: 1
    property real value: 0
    // Last value read from /sys; the files load in any order, so value is computed from both
    property real raw: 0

    Process {
        running: true
        command: ["sh", "-c", "ls -d /sys/class/leds/*kbd_backlight* 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: root.led = text.trim()
        }
    }

    FileView {
        path: root.available ? root.led + "/max_brightness" : ""
        onLoaded: {
            root.max = Math.max(1, parseInt(text()));
            root.value = root.raw / root.max;
        }
    }

    FileView {
        id: level
        path: root.available ? root.led + "/brightness" : ""
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.raw = parseInt(text());
            root.value = root.raw / root.max;
        }
    }

    // Notified by the kernel when the firmware/keys change the level
    FileView {
        path: root.available ? root.led + "/brightness_hw_changed" : ""
        watchChanges: true
        onFileChanged: level.reload()
    }
}

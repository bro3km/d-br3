pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Stay awake (footer of the quick settings, icon in the bar): while on, an idle inhibitor keeps
// lock/Lock.qml from locking after 2 min and turning the screens off after 8 min (its IdleMonitors
// respect inhibitors). Nothing else: locking by hand, lid and power menu work as always.
// In memory only, so it is off after a reload, restart or re-login. Any lock switches it off,
// and it stays off after unlocking.
Singleton {
    id: root

    property bool on: false

    // Lock state from the marker (lock/Lock.qml, lock/lock.sh): every lock writes it first thing,
    // unlocking writes it again, nothing else does. So any change means a lock: switch off.
    // Event based (inotify on the file and its folder, also when it is created or replaced).
    // Not by content: a lock with a quick unlock could already read "unlocked".
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-locked"
        watchChanges: true
        printErrors: false
        onFileChanged: root.on = false
    }

    // The inhibitor needs a surface that is shown: niri ignores inhibitors of hidden surfaces, and
    // the bar (top layer) is hidden behind fullscreen windows, i.e. while presenting. So a 1x1
    // transparent overlay per screen (above fullscreen, no input, no exclusive zone), only while on.
    Variants {
        model: root.on ? Quickshell.screens : []

        PanelWindow {
            id: win

            required property var modelData

            screen: modelData
            anchors {
                bottom: true
                right: true
            }
            implicitWidth: 1
            implicitHeight: 1
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-stayawake"
            // Clicks go through
            mask: Region {}

            IdleInhibitor {
                window: win
                enabled: root.on
            }
        }
    }
}

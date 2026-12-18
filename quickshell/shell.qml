//@ pragma UseQApplication
import Quickshell
import Quickshell.Io
import QtQuick
import qs.lock

// GNOME-style top bar, one per monitor.
ShellRoot {
    id: root

    // Bars hidden (in memory only, a restart shows them again), see TeStInG/bars/run.sh
    property bool barHidden: false

    IpcHandler {
        target: "bar"
        function hide(): void { root.barHidden = true }
        // Not named show: `qs ipc call bar show` is parsed as the `qs ipc show` subcommand
        function unhide(): void { root.barHidden = false }
        function toggle(): void { root.barHidden = !root.barHidden }
        function isVisible(): bool { return !root.barHidden }
    }

    Variants {
        model: Quickshell.screens

        Bar {
            required property var modelData
            screen: modelData
            hidden: root.barHidden
            notifService: notifications
        }
    }

    // Load the wallpaper singleton at start, so its IPC target (Ctrl+Super+W) exists right away
    Component.onCompleted: void Wallpaper

    Lock {}
    WallpaperPicker {}
    WallpaperDeck {}
    Keybinds {}
    OSD { notifService: notifications }
    Notifications { id: notifications }
    FaceToggle {}
}

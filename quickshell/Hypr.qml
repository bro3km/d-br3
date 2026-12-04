pragma Singleton
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

// Hyprland side of Niri.qml: workspaces, focused output and keyboard layout from
// Quickshell.Hyprland, in the shape of niri's IPC objects. Only Niri.qml uses it, and only under
// Hyprland, so under niri it is never created (no Hyprland socket, no process).
Singleton {
    id: root

    // Normal workspaces (special ones have negative ids). idx is the workspace number, which is
    // what the bar shows and the binds use; ref is the Quickshell object for activate().
    readonly property var workspaces: Hyprland.workspaces.values
        .filter(ws => ws.id > 0)
        .map(ws => ({
            id: ws.id,
            idx: ws.id,
            name: ws.name,
            output: ws.monitor?.name ?? "",
            is_active: ws.active,
            is_focused: ws.focused,
            is_urgent: ws.urgent,
            ref: ws
        }))
    readonly property string focusedOutput: Hyprland.focusedMonitor?.name ?? ""

    // Full xkb name of the main keyboard's active layout (e.g. "German"), "" until known
    property string layoutName: ""

    // Switch by the checked numeric id only: the dispatch argument is Lua code under the Lua
    // config, and workspace names can be set by any IPC client (ref.activate() sends the name).
    function focusWorkspace(ws) {
        const id = ws?.id;
        if (typeof id !== "number" || !Number.isSafeInteger(id) || id <= 0)
            return;
        Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })");
    }

    function switchLayout() {
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]);
    }

    Connections {
        target: Hyprland

        // Sent for every keyboard (also virtual ones), so the main keyboard is looked up again
        function onRawEvent(event) {
            if (event.name === "activelayout")
                devices.running = true;
        }
    }

    Process {
        id: devices
        command: ["hyprctl", "-j", "devices"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const kb = JSON.parse(text).keyboards.find(k => k.main);
                    if (kb && typeof kb.active_keymap === "string")
                        root.layoutName = kb.active_keymap;
                } catch (err) {
                    console.warn("hyprctl devices parse error:", err);
                }
            }
        }
    }
}

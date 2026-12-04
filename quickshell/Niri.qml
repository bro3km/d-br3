pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Workspace state from the niri event stream. Under Hyprland the same properties and functions
// come from Hypr.qml instead (the name stays, so the lock screen and greeter need no changes);
// then the niri event stream isn't started, and under niri Hypr.qml is never created.
Singleton {
    id: root

    // Hyprland session: its socket is set and niri's isn't (a niri started from within
    // Hyprland inherits HYPRLAND_INSTANCE_SIGNATURE, but has its own NIRI_SOCKET)
    readonly property bool hyprland: (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "") !== ""
        && (Quickshell.env("NIRI_SOCKET") ?? "") === ""

    // niri's workspaces as sent by the event stream (stays empty under Hyprland)
    property var niriWorkspaces: []
    readonly property var workspaces: hyprland ? Hypr.workspaces : niriWorkspaces
    readonly property string focusedOutput: hyprland
        ? Hypr.focusedOutput
        : workspaces.find(ws => ws.is_focused)?.output ?? ""

    // Keyboard layouts (full xkb names, e.g. "German") and the active index
    property var layoutNames: []
    property int layoutIdx: -1
    // Two-letter code of the active layout; "" until the first event arrives
    readonly property string layoutShort: {
        const name = hyprland ? Hypr.layoutName : layoutNames[layoutIdx];
        if (!name)
            return "";
        if (name.startsWith("German"))
            return "DE";
        if (name.startsWith("English"))
            return "EN";
        return name.slice(0, 2).toUpperCase();
    }

    function switchLayout() {
        if (hyprland)
            Hypr.switchLayout();
        else
            Quickshell.execDetached(["niri", "msg", "action", "switch-layout", "next"]);
    }

    function workspacesFor(output) {
        return workspaces
            .filter(ws => ws.output === output)
            .sort((a, b) => a.idx - b.idx);
    }

    function focusWorkspace(ws) {
        if (hyprland) {
            Hypr.focusWorkspace(ws);
            return;
        }
        Quickshell.execDetached([
            "sh", "-c",
            'niri msg action focus-monitor "$1" && niri msg action focus-workspace "$2"',
            "sh", ws.output, String(ws.idx)
        ]);
    }

    // Hyprland has no workspace overview, there the click does nothing
    function toggleOverview() {
        if (!hyprland)
            Quickshell.execDetached(["niri", "msg", "action", "toggle-overview"]);
    }

    function update(fn) {
        // Copy so bindings on `workspaces` get notified.
        const copy = root.niriWorkspaces.map(ws => Object.assign({}, ws));
        copy.forEach(fn);
        root.niriWorkspaces = copy;
    }

    function handleEvent(ev) {
        if (ev.WorkspacesChanged) {
            root.niriWorkspaces = ev.WorkspacesChanged.workspaces;
        } else if (ev.WorkspaceActivated) {
            const e = ev.WorkspaceActivated;
            const target = root.niriWorkspaces.find(ws => ws.id === e.id);
            if (!target)
                return;
            update(ws => {
                if (ws.output === target.output)
                    ws.is_active = ws.id === e.id;
                if (e.focused)
                    ws.is_focused = ws.id === e.id;
            });
        } else if (ev.WorkspaceUrgencyChanged) {
            const e = ev.WorkspaceUrgencyChanged;
            update(ws => { if (ws.id === e.id) ws.is_urgent = e.urgent; });
        } else if (ev.KeyboardLayoutsChanged) {
            const kl = ev.KeyboardLayoutsChanged.keyboard_layouts;
            root.layoutNames = kl.names;
            root.layoutIdx = kl.current_idx;
        } else if (ev.KeyboardLayoutSwitched) {
            root.layoutIdx = ev.KeyboardLayoutSwitched.idx;
        }
    }

    Process {
        id: eventStream
        command: ["niri", "msg", "--json", "event-stream"]
        running: !root.hyprland

        stdout: SplitParser {
            onRead: line => {
                // Only workspace and keyboard layout events are used; skip the frequent window
                // events (every title change) without parsing them. The active window isn't
                // shown, so WorkspaceActiveWindowChanged is skipped as well.
                if (!line.startsWith('{"KeyboardLayout')
                        && (!line.startsWith('{"Workspace') || line.startsWith('{"WorkspaceActiveWindow')))
                    return;
                try {
                    root.handleEvent(JSON.parse(line));
                } catch (err) {
                    console.warn("niri event parse error:", err);
                }
            }
        }

        // Reconnect if niri restarts or the stream dies.
        onExited: restartTimer.start()
    }

    Timer {
        id: restartTimer
        interval: 1000
        onTriggered: eventStream.running = true
    }
}

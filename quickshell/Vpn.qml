pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick

// NetworkManager VPN and WireGuard connections for the VPN page of the quick settings,
// plus FortiClient profiles (FortiClient does not use NetworkManager).
// Reads and watches only while `watching` is set (menu open): one `nmcli monitor` for
// change events, a list refresh after each event and after each up/down. nmcli always
// gets an argv array (no shell); a connection is only addressed by a checked UUID, the
// name is for display only. No secrets: connections that need one simply fail.
// FortiClient has no event stream: its status is read on open, after a disconnect and
// every 3 s while open. Its commands are fixed argv arrays without any variable; a login
// (password/SAML) only happens in the FortiClient GUI, never from here.
Scope {
    id: root

    property bool watching: false

    // [{ name, uuid, type, state }], state: "activated", "activating", "deactivating" or ""
    property var connections: []
    property bool loaded: false
    property bool listFailed: false
    // uuid -> "up"/"down" while nmcli runs for it
    property var pending: ({})
    // uuid -> true after up/down failed (until the next click or the menu closes)
    property var failed: ({})

    // FortiClient: available only if /usr/bin/forticlient is executable (checked on each open)
    property bool fortiAvailable: false
    // Profile names from `vpn list` (display only, never passed to a command)
    property var fortiProfiles: []
    // "activated", "activating" or ""
    property string fortiState: ""
    // Raw `vpn status` output, only used to find the connected profile's name
    property string fortiStatusText: ""
    property bool fortiBusy: false
    property bool fortiFailed: false
    // The FortiClient CLI refuses to run twice at once ("Another instance of this program
    // is running"), so list, status and disconnect are queued and run one after another
    property bool fortiListWanted: false
    property bool fortiStatusWanted: false
    property bool fortiDisconnectWanted: false
    // The last list read failed: read it again with the next status poll
    property bool fortiListStale: true

    // [{ name, uuid: "", type: "forticlient", state }]
    readonly property var fortiConnections: fortiEntries(fortiAvailable, fortiProfiles, fortiState, fortiStatusText)
    // NetworkManager and FortiClient entries together, active ones first
    readonly property var all: connections.concat(fortiConnections)
        .sort((a, b) => ((b.state !== "") - (a.state !== "")) || a.name.localeCompare(b.name))
    readonly property var activeConnections: all.filter(c => c.state === "activated")

    property bool refreshAgain: false

    signal closeRequested

    onWatchingChanged: {
        if (watching) {
            refresh();
            fortiCheck.running = true;
        } else {
            failed = ({});
            fortiFailed = false;
            refreshAgain = false;
            fortiListWanted = false;
            fortiStatusWanted = false;
            // No stale "Connected" on the next open: the state is read again then
            fortiState = "";
            fortiStatusText = "";
            debounce.stop();
            listProc.running = false;
            fortiCheck.running = false;
            fortiListProc.running = false;
            fortiStatusProc.running = false;
        }
    }

    function isUuid(s) {
        return typeof s === "string"
            && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
    }

    function withKey(map, key, value) {
        const m = Object.assign({}, map);
        m[key] = value;
        return m;
    }

    function withoutKey(map, key) {
        const m = Object.assign({}, map);
        delete m[key];
        return m;
    }

    // One line of `nmcli -t`: fields split at ':', "\:" and "\\" are escaped characters
    function splitTerse(line) {
        const fields = [];
        let cur = "";
        for (let i = 0; i < line.length; i++) {
            const ch = line[i];
            if (ch === "\\" && i + 1 < line.length)
                cur += line[++i];
            else if (ch === ":") {
                fields.push(cur);
                cur = "";
            } else
                cur += ch;
        }
        fields.push(cur);
        return fields;
    }

    function parse(text) {
        const states = ["activated", "activating", "deactivating"];
        const byUuid = {};
        for (const line of text.split("\n")) {
            if (line === "")
                continue;
            const f = splitTerse(line);
            if (f.length !== 4)
                continue;
            const uuid = f[1].toLowerCase();
            if (!isUuid(uuid) || (f[2] !== "vpn" && f[2] !== "wireguard"))
                continue;
            const state = states.includes(f[3]) ? f[3] : "";
            // An active profile can show up twice: keep the active line
            if (byUuid[uuid] && byUuid[uuid].state !== "")
                continue;
            byUuid[uuid] = { name: f[0], uuid: uuid, type: f[2], state: state };
        }
        return Object.values(byUuid)
            .sort((a, b) => ((b.state !== "") - (a.state !== "")) || a.name.localeCompare(b.name));
    }

    // `forticlient vpn list`: indented profile lines below section headers ending in ':'
    function parseForti(text) {
        const names = [];
        for (const line of text.split("\n")) {
            const name = line.trim();
            if (!/^\s/.test(line) || name === "" || name.endsWith(":") || name.length > 128
                    || /[\x00-\x1f\x7f]/.test(name) || names.includes(name))
                continue;
            names.push(name);
        }
        return names;
    }

    // `forticlient vpn status`: the format when connected is unknown, so only an exact
    // "Status: Connected"/"Status: Connecting" counts; everything else (e.g. "Status: Not
    // Running", "Status: Unconnected") is disconnected
    function parseFortiState(text) {
        const line = text.split("\n").find(l => /^\s*status\s*:/i.test(l)) ?? "";
        if (/^\s*status\s*:\s*connected\b/i.test(line))
            return "activated";
        if (/^\s*status\s*:\s*connecting\b/i.test(line))
            return "activating";
        return "";
    }

    // The profile the status output names exactly, as a whole line or as the value after
    // "key:" (the status line itself excluded); without an exact match the only profile,
    // with several profiles none
    function fortiOwner(names, statusText) {
        const candidates = [];
        for (const line of statusText.split("\n")) {
            if (/^\s*status\s*:/i.test(line))
                continue;
            const t = line.trim();
            candidates.push(t);
            const i = t.indexOf(":");
            if (i >= 0)
                candidates.push(t.slice(i + 1).trim());
        }
        return names.find(n => candidates.includes(n)) ?? (names.length === 1 ? names[0] : "");
    }

    // The state belongs to the owning profile; without profiles to a generic entry
    function fortiEntries(available, profiles, state, statusText) {
        if (!available)
            return [];
        const names = profiles.length > 0 || state === "" ? profiles : ["FortiClient"];
        const owner = state === "" ? "" : fortiOwner(names, statusText);
        return names.map(n => ({ name: n, uuid: "", type: "forticlient", state: n === owner ? state : "" }));
    }

    function refresh() {
        if (!watching)
            return;
        if (listProc.running) {
            refreshAgain = true;
            return;
        }
        listProc.running = true;
    }

    function fortiRefresh(withList) {
        if (!watching || !fortiAvailable)
            return;
        if (withList)
            fortiListWanted = true;
        fortiStatusWanted = true;
        fortiNext();
    }

    // Starts the next queued FortiClient call, but only while none is running. Called
    // again whenever one of them ends.
    function fortiNext() {
        if (fortiListProc.running || fortiStatusProc.running || fortiDisconnect.running)
            return;
        if (fortiDisconnectWanted) {
            fortiDisconnectWanted = false;
            fortiDisconnect.running = true;
        } else if (!watching || !fortiAvailable) {
            return;
        } else if (fortiListWanted) {
            fortiListWanted = false;
            fortiListProc.running = true;
        } else if (fortiStatusWanted) {
            fortiStatusWanted = false;
            fortiStatusProc.running = true;
        }
    }

    // Click on a connection: down if it is (coming) up, otherwise up
    function toggle(uuid) {
        const c = connections.find(c => c.uuid === uuid);
        if (!c || !isUuid(c.uuid) || pending[c.uuid] !== undefined)
            return;
        const action = c.state === "activated" || c.state === "activating" ? "down" : "up";
        failed = withoutKey(failed, c.uuid);
        pending = withKey(pending, c.uuid, action);
        const proc = actionComponent.createObject(root, { uuid: c.uuid, action: action }) as Process;
        if (proc)
            proc.running = true;
        else
            finish(c.uuid, false);
    }

    function finish(uuid, ok) {
        pending = withoutKey(pending, uuid);
        if (!ok && watching)
            failed = withKey(failed, uuid, true);
        refresh();
    }

    // Click on a FortiClient profile: disconnect if exactly this profile is connected,
    // otherwise open the GUI for the login (password/SAML) and ask to close the menu.
    // The name is only compared, never passed to a command.
    function fortiToggle(name) {
        if (!fortiAvailable || fortiBusy)
            return;
        fortiFailed = false;
        if (fortiConnections.some(c => c.name === name && c.state === "activated")) {
            fortiBusy = true;
            fortiDisconnectWanted = true;
            fortiNext();
        } else {
            Quickshell.execDetached(["/usr/bin/forticlient", "gui"]);
            closeRequested();
        }
    }

    Process {
        id: listProc
        command: ["nmcli", "-t", "-e", "yes", "-f", "NAME,UUID,TYPE,STATE", "connection", "show"]
        stdout: StdioCollector { id: listOut }
        onExited: code => {
            if (!root.watching)
                return;
            root.listFailed = code !== 0;
            if (code === 0)
                root.connections = root.parse(listOut.text);
            root.loaded = true;
            if (root.refreshAgain) {
                root.refreshAgain = false;
                debounce.restart();
            }
        }
    }

    // Change events from NetworkManager; only the fact that something changed is used
    Process {
        running: root.watching
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: debounce.restart()
        }
    }

    Timer {
        id: debounce
        interval: 300
        onTriggered: root.refresh()
    }

    // One process per up/down, so several connections can change at once. It ends by
    // itself (nmcli waits at most 30 s for the result), even if the menu closes meanwhile.
    Component {
        id: actionComponent

        Process {
            id: proc
            property string uuid
            property string action
            property int exitCode: -1

            command: ["nmcli", "-w", "30", "connection", proc.action, "uuid", proc.uuid]
            // Read (and drop) the output, so nmcli never writes into a closed pipe
            stdout: StdioCollector {}
            stderr: StdioCollector {}
            onExited: code => proc.exitCode = code
            // Also ends here if nmcli stopped without an exit code
            onRunningChanged: if (!running) Qt.callLater(proc.end)

            function end() {
                root.finish(proc.uuid, proc.exitCode === 0);
                proc.destroy();
            }
        }
    }

    // --- FortiClient ---

    // Is FortiClient installed? A missing binary then never gets started (no log noise)
    Process {
        id: fortiCheck
        command: ["test", "-x", "/usr/bin/forticlient"]
        onExited: code => {
            if (!root.watching)
                return;
            root.fortiAvailable = code === 0;
            if (root.fortiAvailable)
                root.fortiRefresh(true);
        }
    }

    Process {
        id: fortiListProc
        command: ["/usr/bin/forticlient", "vpn", "list"]
        stdout: StdioCollector { id: fortiListOut }
        stderr: StdioCollector {}
        // A failed read keeps the last list (no flicker) and is repeated with the next poll
        onExited: code => {
            if (!root.watching)
                return;
            root.fortiListStale = code !== 0;
            if (code === 0)
                root.fortiProfiles = root.parseForti(fortiListOut.text);
        }
        onRunningChanged: if (!running) Qt.callLater(root.fortiNext)
    }

    Process {
        id: fortiStatusProc
        command: ["/usr/bin/forticlient", "vpn", "status"]
        stdout: StdioCollector { id: fortiStatusOut }
        stderr: StdioCollector {}
        // A failed read counts as disconnected: never show a stale "Connected"
        onExited: code => {
            if (!root.watching)
                return;
            root.fortiStatusText = code === 0 ? fortiStatusOut.text : "";
            root.fortiState = code === 0 ? root.parseFortiState(fortiStatusOut.text) : "";
        }
        onRunningChanged: if (!running) Qt.callLater(root.fortiNext)
    }

    // Poll only while open; a run still in progress is not started twice
    Timer {
        interval: 3000
        repeat: true
        running: root.watching && root.fortiAvailable
        onTriggered: if (!fortiStatusProc.running) root.fortiRefresh(root.fortiListStale)
    }

    // Ends by itself, even if the menu closes meanwhile
    Process {
        id: fortiDisconnect
        property int exitCode: -1
        command: ["/usr/bin/forticlient", "vpn", "disconnect"]
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: exitCode = -1
        onExited: code => exitCode = code
        onRunningChanged: if (!running) Qt.callLater(end)

        function end() {
            root.fortiBusy = false;
            if (exitCode !== 0 && root.watching)
                root.fortiFailed = true;
            root.fortiRefresh(true);
        }
    }
}

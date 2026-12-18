pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Paired phone over KDE Connect: state from scripts/phone.py (D-Bus signals, no polling)
// and the actions of the phone panel (PhoneButton.qml, PhonePanel.qml). Every process gets
// an argv array; values from the phone or the user are single arguments after "--", so
// busctl never reads them as options. Actions don't start the daemon (--auto-start=no),
// only start() does.
Singleton {
    id: root

    property bool daemon: false
    property string deviceId: ""
    property string name: ""
    property bool reachable: false
    property string ip: ""
    // Battery in percent, -1 = unknown
    property int charge: -1
    property bool charging: false
    // [{ id, app, title, text, dismissable, replyId, time }], newest first
    property var notifications: []

    readonly property bool validId: /^[A-Za-z0-9_]+$/.test(deviceId)
    readonly property bool validIp: /^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$/.test(ip)
    readonly property bool connected: daemon && reachable && validId

    // Mirror connection: "wifi", "auto" (USB if adb sees a USB device, else Wi-Fi) or "usb"
    property string mirrorMode: "auto"
    // From the click until the start fails or a few seconds after it (until pgrep can see the
    // new scrcpy). A plain flag, not a binding on the processes: those ids are gone first when
    // a reload tears the old instance down
    property bool mirrorBusy: false

    // Delay before phone.py is restarted, doubles up to 60 s while it keeps failing
    property int restartDelay: 5000

    function apply(line) {
        let s;
        try {
            s = JSON.parse(line);
        } catch (err) {
            console.warn("phone.py parse error:", err);
            return;
        }
        restartDelay = 5000;
        daemon = s.daemon === true;
        deviceId = typeof s.id === "string" ? s.id : "";
        name = typeof s.name === "string" ? s.name : "";
        reachable = s.reachable === true;
        ip = typeof s.ip === "string" ? s.ip : "";
        charge = Number.isInteger(s.charge) ? s.charge : -1;
        charging = s.charging === true;
        notifications = Array.isArray(s.notifications)
            ? s.notifications.filter(n => n && /^[A-Za-z0-9_]+$/.test(n.id)) : [];
    }

    // D-Bus object path of the phone (plus a plugin), "" if the id is not safe
    function devicePath(plugin) {
        if (!validId) {
            console.warn("Phone: invalid device id, action aborted");
            return "";
        }
        return "/modules/kdeconnect/devices/" + deviceId + plugin;
    }

    // busctl call on kdeconnectd; args = [signature, values...] or []
    function call(path, iface, method, args) {
        if (path === "")
            return;
        Quickshell.execDetached(["busctl", "--user", "--auto-start=no", "--",
            "call", "org.kde.kdeconnect", path, iface, method].concat(args));
    }

    function plugin(name, method, args) {
        call(devicePath("/" + name), "org.kde.kdeconnect.device." + name, method, args ?? []);
    }

    // notify-send bodies may be rendered as markup: escape what comes from outside
    function notify(summary, body) {
        const esc = String(body).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        Quickshell.execDetached(["notify-send", "-a", "Phone", "--", summary, esc]);
    }

    function ring() { plugin("findmyphone", "ring"); }
    function ping() { plugin("ping", "sendPing"); }
    // kdeconnectd sends its current clipboard content
    function sendClipboard() { plugin("clipboard", "sendClipboard"); }

    function sendFile() {
        if (validId && !filePicker.running)
            filePicker.running = true;
    }

    function dismiss(id) {
        if (!/^[A-Za-z0-9_]+$/.test(id))
            return;
        const path = devicePath("/notifications/" + id);
        if (path === "")
            return;
        call(path, "org.kde.kdeconnect.device.notifications.notification", "dismiss", []);
        // Gone right away, the phone confirms through phone.py
        notifications = notifications.filter(n => n.id !== id);
    }

    function clearAll() {
        for (const n of notifications.filter(n => n.dismissable))
            dismiss(n.id);
    }

    function reply(replyId, text) {
        if (typeof replyId !== "string" || replyId === "" || typeof text !== "string" || text.trim() === "")
            return;
        plugin("notifications", "sendReply", ["ss", replyId, text]);
    }

    // Stops kdeconnectd, the pairing stays
    function quit() {
        Quickshell.execDetached(["busctl", "--user", "--auto-start=no", "--", "call", "org.kde.kdeconnect",
            "/MainApplication", "org.qtproject.Qt.QCoreApplication", "quit"]);
    }

    // Starts kdeconnectd through D-Bus activation and looks for the phone right away
    function start() {
        Quickshell.execDetached(["busctl", "--user", "call", "org.kde.kdeconnect",
            "/modules/kdeconnect", "org.kde.kdeconnect.daemon", "forceOnNetworkChange"]);
    }

    // --- Mirror (scrcpy) ---
    function mirror() {
        if (!connected || mirrorBusy)
            return;
        mirrorBusy = true;
        mirrorCheck.running = true;
    }

    function mirrorFailed(summary, body) {
        mirrorBusy = false;
        notify(summary, body);
    }

    function mirrorWifi() {
        if (!validIp) {
            mirrorFailed("Mirror failed", "No Wi-Fi address of the phone");
            return;
        }
        // Lighter stream over Wi-Fi (the phone encodes HEVC in hardware), USB keeps full quality
        startScrcpy(["--tcpip=" + ip, "--max-size=1280", "--video-bit-rate=6M", "--max-fps=60", "--video-codec=h265"]);
    }

    // Detached, so the mirror survives a quickshell reload; the script reports errors itself.
    // The phone's own display goes off, mirroring (and sound) keeps running
    function startScrcpy(args) {
        Quickshell.execDetached(["bash", Quickshell.shellDir + "/scripts/mirror.sh"].concat(args, ["--turn-screen-off"]));
        mirrorStarted.restart();
    }

    Timer {
        id: mirrorStarted
        interval: 3000
        onTriggered: root.mirrorBusy = false
    }

    // Started from somewhere else counts too
    Process {
        id: mirrorCheck
        command: ["pgrep", "-x", "scrcpy"]
        onExited: code => {
            if (code === 0)
                root.mirrorFailed("Mirror is already running", "");
            else if (root.mirrorMode === "usb")
                root.startScrcpy(["-d"]);
            else if (root.mirrorMode === "wifi")
                root.mirrorWifi();
            else
                adbDevices.running = true;
        }
    }

    Process {
        id: adbDevices
        command: ["adb", "devices"]
        stdout: StdioCollector { id: adbOut }
        onExited: code => {
            if (code !== 0) {
                root.mirrorFailed("Mirror failed", "adb is not working");
                return;
            }
            // "<serial>\t<state>"; network devices are "ip:port" or mDNS names
            const usb = adbOut.text.split("\n").slice(1)
                .map(l => l.trim().split(/\s+/))
                .filter(f => f.length >= 2 && !f[0].includes(":") && !f[0].includes("._adb") && !f[0].startsWith("emulator-"));
            if (usb.some(f => f[1] === "device"))
                root.startScrcpy(["-d"]);
            else if (usb.some(f => f[1] === "unauthorized"))
                root.mirrorFailed("Mirror failed", "USB debugging is not authorized on the phone");
            else
                root.mirrorWifi();
        }
    }

    // --- Send file ---
    Process {
        id: filePicker
        command: ["zenity", "--file-selection", "--title=Send file to phone"]
        stdout: StdioCollector { id: pickedFile }
        onExited: code => {
            // Cancelled: code 1
            const path = pickedFile.text.replace(/\n$/, "");
            if (code !== 0 || !path.startsWith("/") || path.includes("\n"))
                return;
            const url = "file://" + path.split("/").map(encodeURIComponent).join("/");
            root.plugin("share", "shareUrl", ["s", url]);
        }
    }

    // --- State stream ---
    Process {
        id: watcher
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/phone.py"]
        running: true
        // phone.py exits when this pipe closes (quickshell quit or reloaded)
        stdinEnabled: true

        stdout: SplitParser {
            onRead: line => root.apply(line)
        }

        // Restart if the script dies; with backoff, so a broken setup (no python-gi) doesn't loop
        onExited: {
            root.daemon = false;
            restartTimer.interval = root.restartDelay;
            root.restartDelay = Math.min(60000, root.restartDelay * 2);
            restartTimer.start();
        }
    }

    Timer {
        id: restartTimer
        onTriggered: watcher.running = true
    }
}

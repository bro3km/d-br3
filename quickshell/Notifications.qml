pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import QtQml
import QtQuick

// Notification server (the only one on the system): a pill at the top of the focused screen,
// hover or click opens it (design N2).
// Everything from a notification is foreign text: shown as plain text only, no markup, no links,
// images only from local files or image data. The look is in NotificationWindow.qml.
Scope {
    id: root

    // Hovering the pill pauses all timeouts
    property bool hovered: false

    // Do not disturb (memory only): normal and low notifications skip the pop-up, they only
    // go to the list. Critical ones still pop up.
    property bool dnd: false
    // Ids of live notifications kept out of the pop-up
    property var silenced: ({})

    // Distance of the pill from the top screen edge, default under the bar; the corner test bar
    // sets it through IPC to sit in the free strip
    readonly property int defaultPillTop: Theme.barHeight + 6
    property int pillTop: defaultPillTop

    // Notification panel (NotificationCenter.qml): open on one output at a time
    property bool centerOpen: false
    property string centerOutput: ""

    // History for the panel, newest first, at most 50, memory only. Entries are copies: { key,
    // id, live (the notification while it is alive, else null), summary, body, appName, icon,
    // time, read, critical }. Expired pop-ups stay, closed ones (dismissed or by the app) go.
    property var history: []
    property int seq: 0
    readonly property bool hasUnread: history.some(e => !e.read)

    // State file for the test bars' bell (TeStInG/bars/NotificationsStub.qml): written on every
    // change of dnd/hasUnread and once at start. Nothing is written without XDG_RUNTIME_DIR.
    readonly property string stateDir: Quickshell.env("XDG_RUNTIME_DIR") ?? ""
    readonly property string stateJson: JSON.stringify({ dnd: dnd, unread: hasUnread })
    onStateJsonChanged: writeState()
    Component.onCompleted: writeState()
    function writeState() {
        if (stateDir !== "")
            stateFile.setText(stateJson);
    }

    FileView {
        id: stateFile
        path: root.stateDir === "" ? "" : root.stateDir + "/quickshell-notif-state.json"
        preload: false
        atomicWrites: true
    }

    // Live notifications that may pop up (not silenced by do not disturb)
    readonly property var items: daemon.trackedNotifications.values.filter(n => !silenced[n.id])
    readonly property int count: items.length
    readonly property alias server: daemon

    // Data for the collapsed pill: the newest notification and up to 3 icons. Keeps the last
    // value while the pill fades out, when the notifications are already gone.
    property var last: ({ title: "", body: "", icons: [], critical: false })
    readonly property var head: count > 0 ? {
        title: plain(items[count - 1].summary),
        body: plain(items[count - 1].body),
        icons: items.slice(-3).reverse().map(n => iconSource(n)),
        critical: items.some(n => n.urgency === NotificationUrgency.Critical)
    } : last
    onHeadChanged: if (count > 0) last = head

    // Arrival times by notification id, for the "App · 3 min" line
    property var arrived: ({})

    // Image source of a notification: only image data or local files, theme icons by name.
    // Anything with another scheme (http, https, ...) is dropped.
    function local(s) {
        if (!s)
            return "";
        if (s.startsWith("image://qsimage/") || s.startsWith("file:///"))
            return s;
        if (s.startsWith("/"))
            return "file://" + s;
        if (s.includes(":") || s.includes("/"))
            return "";
        const p = Quickshell.iconPath(s, true);
        return p.startsWith("/") ? "file://" + p : p;
    }

    // Body text for plain-text display. Some apps send markup although none is announced:
    // line breaks stay, other tags are dropped, entities are decoded (& last, so "&amp;lt;"
    // stays "&lt;"). Cut first and bounded tag length, so hostile input stays linear.
    function plain(s) {
        return String(s ?? "").slice(0, 32000)
            .replace(/<br\s*\/?>/gi, "\n")
            .replace(/<\/?(?:b|i|u|a|span|img)\b[^>]{0,200}>/gi, "")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'")
            .replace(/&amp;/g, "&");
    }

    function iconSource(n) {
        return local(n.image) || local(n.appIcon);
    }

    // --- History ---
    // New notification: copy into the history (a replace drops the old entry of the same id)
    function record(n) {
        const e = {
            key: ++seq,
            id: n.id,
            live: n,
            summary: String(n.summary).slice(0, 1000),
            body: String(n.body).slice(0, 32000),
            appName: String(n.appName).slice(0, 200),
            icon: iconSource(n),
            time: Date.now(),
            read: centerOpen,
            critical: n.urgency === NotificationUrgency.Critical
        };
        history = [e].concat(history.filter(h => !(h.live && h.id === n.id))).slice(0, 50);
    }

    // A live notification was replaced (same object, new content): update its entry, unread
    // again, back to the top
    function refresh(n) {
        const old = history.find(h => h.live && h.id === n.id);
        if (!old)
            return;
        arrived[n.id] = Date.now();
        const e = Object.assign({}, old, {
            summary: String(n.summary).slice(0, 1000),
            body: String(n.body).slice(0, 32000),
            appName: String(n.appName).slice(0, 200),
            icon: iconSource(n),
            time: arrived[n.id],
            read: centerOpen,
            critical: n.urgency === NotificationUrgency.Critical
        });
        history = [e].concat(history.filter(h => h !== old));
    }

    // Pop-up timed out: the entry stays, only without the notification
    function archive(n) {
        history = history.map(e => e.live && e.id === n.id ? Object.assign({}, e, { live: null }) : e);
    }

    // Closed by the user or the app (CloseNotification): gone from the history too
    function forget(id) {
        history = history.filter(e => !(e.live && e.id === id));
        delete silenced[id];
    }

    function markRead() {
        history = history.map(e => e.read ? e : Object.assign({}, e, { read: true }));
    }

    // Default action of an entry (only while it is alive), then close it
    function activate(e) {
        const n = e.live;
        if (!n)
            return;
        const d = Array.from(n.actions).find(a => a.identifier === "default");
        if (d)
            d.invoke();
        if (n.tracked)
            n.dismiss();
    }

    function remove(e) {
        if (e.live)
            e.live.dismiss();
        else
            history = history.filter(h => h.key !== e.key);
    }

    function clearAll() {
        daemon.trackedNotifications.values.slice().forEach(n => n.dismiss());
        history = [];
    }

    // --- Panel ---
    function openCenter(output) {
        centerOutput = output;
        centerOpen = true;
    }

    function toggleCenter(output) {
        if (centerOpen && centerOutput === output)
            centerOpen = false;
        else
            openCenter(output);
    }

    onCenterOpenChanged: if (centerOpen) markRead()

    // The focused output, else the first one
    readonly property string focusedName: Niri.focusedOutput || (Quickshell.screens[0]?.name ?? "")

    IpcHandler {
        target: "notifications"
        function toggle(): void { root.toggleCenter(root.focusedName) }
        function open(): void { root.openCenter(root.focusedName) }
        function close(): void { root.centerOpen = false }
        function toggleDnd(): void { root.dnd = !root.dnd }
        function isDnd(): bool { return root.dnd }
        function setPillTop(px: int): void { root.pillTop = Math.max(0,Math.min(200, px)) }
        function resetPillTop(): void { root.pillTop = root.defaultPillTop }
    }

    NotificationServer {
        id: daemon
        keepOnReload: true
        actionsSupported: true
        inlineReplySupported: true
        imageSupported: true
        // Text is shown as plain text, so no markup is announced
        bodyMarkupSupported: false

        onNotification: n => {
            const id = n.id;
            root.arrived[id] = Date.now();
            if (root.dnd && n.urgency !== NotificationUrgency.Critical)
                root.silenced = Object.assign({}, root.silenced, { [id]: true });
            root.record(n);
            n.closed.connect(() => root.forget(id));
            n.tracked = true;
        }
    }

    // One timer per notification
    Instantiator {
        model: daemon.trackedNotifications
        delegate: NotificationTimer {
            paused: root.hovered
            onExpiring: root.archive(modelData)
        }
    }

    // Replaces (replaces_id) change the existing notification and do not signal again
    Instantiator {
        model: daemon.trackedNotifications
        delegate: Connections {
            required property var modelData
            target: modelData
            function onSummaryChanged() { root.refresh(modelData) }
            function onBodyChanged() { root.refresh(modelData) }
            function onAppIconChanged() { root.refresh(modelData) }
            function onImageChanged() { root.refresh(modelData) }
        }
    }

    Variants {
        model: Quickshell.screens

        NotificationWindow {
            required property var modelData
            screen: modelData
            outputName: modelData.name
            service: root
        }
    }
}

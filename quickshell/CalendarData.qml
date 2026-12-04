pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Google Calendar events for the calendar popup, from scripts/gcal.py (one script run at a
// time for all bars). First only the cache is read; while a popup is open the events are
// reloaded when they are older than 10 minutes, and then every 10 minutes.
Singleton {
    id: root

    readonly property string cachePath: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/quickshell/gcal.json"
    readonly property int maxAge: 10 * 60 * 1000

    // {start: Date, end: Date, allDay, title, location, calendar}, sorted by start
    property var events: []
    // "yyyy-MM-dd" -> events on that day (multi-day events on every day)
    property var byDay: ({})
    property bool configured: true
    property string error: ""
    // Time of the last successful download and of the last run (ms)
    property real fetched: 0
    property real attempted: 0
    readonly property bool loading: proc.running
    // Open popups; the timer only runs while there is one
    property int viewers: 0

    // One colour per calendar (index 1, 2, ...): calendar 1 in the accent colour, the others
    // with the hue turned away from it (2: opposite), so they differ for every wallpaper
    function color(calendar) {
        const a = Theme.accent;
        if (calendar <= 1)
            return a;
        const turns = [0.5, 0.25, 0.75, 0.125, 0.625];
        // Nearly grey accents have no usable hue: start from blue
        const hue = a.hslSaturation < 0.15 ? 0.6 : a.hslHue;
        return Qt.hsla((hue + turns[(calendar - 2) % turns.length]) % 1, Math.max(a.hslSaturation, 0.6),
            Math.min(Math.max(a.hslLightness, 0.6), 0.72), 1);
    }

    function dayKey(d) {
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
    }

    function refresh(force) {
        const now = Date.now();
        // Errors are retried after a minute at the earliest, not on every open
        if (proc.running || (!force && (now - fetched < maxAge || now - attempted < 60000)))
            return;
        attempted = now;
        proc.running = true;
    }

    // Local time without zone ("2026-11-08T10:00:00"), as written by gcal.py
    function parseTime(s) {
        const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)/.exec(String(s));
        return m ? new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5]) : null;
    }

    // Takes the JSON of gcal.py or of the cache; older data than shown is ignored
    function apply(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            return false;
        }
        if (!data || !Array.isArray(data.events))
            return false;
        configured = data.configured !== false;
        error = typeof data.error === "string" ? data.error : "";
        const time = (Number(data.fetched) || 0) * 1000;
        if (time < fetched)
            return true;
        fetched = time;

        const list = [];
        for (const e of data.events) {
            const start = parseTime(e?.start), end = parseTime(e?.end);
            if (!start || !end)
                continue;
            list.push({
                start: start,
                end: end < start ? start : end,
                allDay: e.allDay === true,
                title: String(e.title ?? ""),
                location: String(e.location ?? ""),
                calendar: Number(e.calendar) || 1
            });
        }
        list.sort((a, b) => (a.start - b.start) || (b.allDay - a.allDay));

        const days = {};
        for (const e of list) {
            // Last day: the end is exclusive (all-day events, timed ones ending at midnight)
            const last = e.end > e.start ? new Date(e.end.getTime() - 1) : e.start;
            const d = new Date(e.start.getFullYear(), e.start.getMonth(), e.start.getDate());
            for (let i = 0; d <= last && i < 366; i++) {
                const key = dayKey(d);
                (days[key] = days[key] ?? []).push(e);
                d.setDate(d.getDate() + 1);
            }
        }
        for (const key in days)
            days[key].sort((a, b) => (b.allDay - a.allDay) || (a.start - b.start));

        events = list;
        byDay = days;
        return true;
    }

    // The next n events that have not ended yet
    function upcoming(now, n) {
        return events.filter(e => e.end > now).slice(0, n);
    }

    // Read right when the singleton is created, so refresh() knows the cache's age
    FileView {
        id: cacheFile
        path: root.cachePath
        blockAllReads: true
        printErrors: false
    }
    Component.onCompleted: apply(cacheFile.text())

    Process {
        id: proc
        // -I: no PYTHONPATH or user site; window generous enough for browsing
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/gcal.py", "--back", "3", "--ahead", "12"]
        stdout: StdioCollector {
            onStreamFinished: if (!root.apply(text)) root.error = "Kalender-Script fehlgeschlagen"
        }
    }

    Timer {
        interval: root.maxAge
        repeat: true
        running: root.viewers > 0
        onTriggered: root.refresh(true)
    }
}

pragma Singleton
// CPU, RAM and storage usage from /proc and df for the lock screen.
// Only runs while someone shows it (users > 0).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property int users: 0
    readonly property bool detailed: users > 0
    property real cpu: 0
    property real mem: 0
    property real disk: 0
    property string memText: ""
    property string diskText: ""
    property string uptime: ""
    property var lastCpu: null
    property int ticks: 0

    function size(b) { return b >= 1e12 ? (b / 1e12).toFixed(1) + " TB" : (b / 1e9).toFixed(0) + " GB" }

    // /proc is read instantly: wait for the content, otherwise text() returns nothing right after start (NaN)
    FileView { id: statFile; path: "/proc/stat"; blockAllReads: true }
    FileView { id: memFile; path: "/proc/meminfo"; blockAllReads: true }
    FileView { id: upFile; path: "/proc/uptime"; blockAllReads: true }

    // All mounted drives together (not just /): each device once (Btrfs subvolumes!), without the EFI partition
    Process {
        id: dfProc
        command: ["df", "-B1", "--output=source,fstype,used,size"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = {};
                let used = 0, total = 0;
                for (const line of text.trim().split("\n").slice(1)) {
                    const [src, fs, u, t] = line.trim().split(/\s+/);
                    if (!src?.startsWith("/dev/") || fs === "vfat" || seen[src]) continue;
                    seen[src] = true;
                    used += Number(u);
                    total += Number(t);
                }
                if (total <= 0) return;
                root.disk = used / total;
                root.diskText = root.size(used) + " / " + root.size(total);
            }
        }
    }

    Timer {
        interval: 2000
        running: root.detailed
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            statFile.reload(); memFile.reload();
            const c = statFile.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
            const idle = c[3] + c[4], total = c.reduce((a, b) => a + b, 0);
            if (isFinite(idle) && total > 0) {
                if (root.lastCpu) {
                    const dt = total - root.lastCpu.total;
                    root.cpu = dt > 0 ? 1 - (idle - root.lastCpu.idle) / dt : 0;
                }
                root.lastCpu = { idle, total };
            }

            const m = {};
            memFile.text().split("\n").forEach(l => { const p = l.split(/:\s+/); if (p[1]) m[p[0]] = parseInt(p[1]); });
            if (m.MemTotal > 0 && m.MemAvailable >= 0) {
                root.mem = 1 - m.MemAvailable / m.MemTotal;
                root.memText = ((m.MemTotal - m.MemAvailable) / 1048576).toFixed(1) + " / " + (m.MemTotal / 1048576).toFixed(1) + " GB";
            }

            upFile.reload();
            const s = Math.floor(parseFloat(upFile.text()));
            if (isFinite(s)) root.uptime = Math.floor(s / 3600) + " h " + Math.floor(s % 3600 / 60) + " min";
            // Storage barely changes: df every 30 s instead of every tick
            if (root.ticks++ % 15 === 0)
                dfProc.running = true;
        }
        onRunningChanged: root.ticks = 0
    }
}

pragma Singleton
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import Qt.labs.folderlistmodel

// Wallpaper: images from the folders below, shown by swaybg.
// The chosen image is remembered as a symlink that swaybg loads at login (niri startup.kdl).
// Its accent colour goes to the bar, lock screen and niri focus ring (scripts/accent.py).
// With the picker's shuffle button on, the first shell start of each boot picks a random one.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property var dirs: [home + "/Pictures/wallpapers"]
    readonly property string link: home + "/.local/state/quickshell/wallpaper"
    readonly property var filters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.bmp", "*.JPG", "*.JPEG", "*.PNG","*.gif"]

    // All images of all folders, in folder order
    property var images: []
    // Current wallpaper, as its path in images if it is one of them (see resolveProc)
    property string current: ""
    property bool currentKnown: false
    // random() waits for resolveProc
    property bool randomPending: false

    // Random on startup: the state file holds the ID of the last boot that was handled, anything
    // else is off. Switching on stores the running boot, so the first change is on the next one.
    readonly property var bootPattern: /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/
    property bool randomOnStartup: false
    // This start changes the wallpaper, as soon as the images and the current one are known
    property bool startupPending: false

    function toggleRandomOnStartup() {
        startupFile.setText(randomOnStartup ? "" : bootFile.text().trim());
    }

    function runStartupRandom() {
        if (!startupPending || !currentKnown || models.count < dirs.length)
            return;
        for (let i = 0; i < models.count; i++) {
            if (models.objectAt(i)?.status !== FolderListModel.Ready)
                return;
        }
        startupPending = false;
        random();
    }

    Component.onCompleted: {
        const last = startupFile.text().trim();
        randomOnStartup = bootPattern.test(last);
        const boot = bootFile.text().trim();
        if (!randomOnStartup || !bootPattern.test(boot) || last === boot)
            return;
        // Marker first and synchronously: without it every reload would change the wallpaper
        startupPending = true;
        startupFile.setText(boot);
    }

    FileView {
        id: bootFile
        path: "/proc/sys/kernel/random/boot_id"
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: startupFile
        path: root.home + "/.local/state/quickshell/random-on-startup"
        blockLoading: true
        blockWrites: true
        printErrors: false
        onSaved: root.randomOnStartup = root.bootPattern.test(text().trim())
        onSaveFailed: {
            root.startupPending = false;
            // setText() skips text it already has, so drop what wasn't written
            reload();
        }
    }

    // Small previews for the picker, so it doesn't decode the full images (some are 25 MB).
    // Made once per image in grid order (top to bottom), redone when the image is newer.
    readonly property string thumbDir: home + "/.cache/quickshell/wallpaper-thumbs"
    // Images whose preview is ready: path -> true
    property var thumbs: ({})

    function thumb(path) {
        return "file://" + thumbDir + "/" + Qt.md5(path) + ".jpg";
    }

    onImagesChanged: {
        thumbTimer.restart();
        resolve();
    }

    // rebuild() runs once per folder, wait for the last one
    Timer {
        id: thumbTimer
        interval: 300
        onTriggered: {
            if (thumbProc.running)
                thumbProc.pending = true;
            else
                thumbProc.running = true;
        }
    }

    Process {
        id: thumbProc

        property bool pending: false

        // Arguments: image and its preview, in pairs. Previews that are up to date are
        // reported right away; only missing or old ones start magick (4 at a time).
        command: ["sh", "-c",
            'mkdir -p "$1"; shift; exec 3>&1; while [ $# -gt 1 ]; do '
            + 'if [ "$2" -nt "$1" ]; then printf "%s\\n" "$1" >&3; else printf "%s\\0%s\\0" "$1" "$2"; fi; shift 2; '
            + 'done | xargs -0 -r -n 2 -P 4 sh -c \''
            + 'magick "$1[0]" -auto-orient -thumbnail 480x300^ -gravity center '
            + '-extent 480x300 -quality 85 "$2.tmp.jpg" && mv "$2.tmp.jpg" "$2"; '
            + '[ -e "$2" ] && printf "%s\\n" "$1"\' sh',
            "sh", root.thumbDir].concat(...root.images.map(p => [p, root.thumbDir + "/" + Qt.md5(p) + ".jpg"]))
        stdout: SplitParser {
            onRead: line => {
                const t = Object.assign({}, root.thumbs);
                t[line] = true;
                root.thumbs = t;
            }
        }
        onExited: if (pending) { pending = false; running = true }
    }

    function rebuild() {
        const list = [];
        for (let i = 0; i < models.count; i++) {
            const m = models.objectAt(i);
            for (let j = 0; j < m.count; j++) {
                const path = m.get(j, "filePath");
                // FolderListModel lists the working directory instead of a missing folder
                if (path.startsWith(dirs[i] + "/"))
                    list.push(path);
            }
        }
        images = list;
    }

    function set(path) {
        // A choice made meanwhile wins over the random one at startup
        startupPending = false;
        randomPending = false;
        current = path;
        resolve();
        // Start the new swaybg first, then stop the old one, so there is no flash in between
        Quickshell.execDetached(["sh", "-c",
            'mkdir -p -- "$(dirname -- "$2")" && ln -sfn -- "$1" "$2" && old=$(pgrep -x swaybg); '
            + 'setsid -f swaybg -m fill -i "$2" >/dev/null 2>&1; python3 -I "$3" "$1" >/dev/null 2>&1; '
            + 'sleep 0.5; [ -n "$old" ] && kill $old; sh "$4"',
            "sh", path, link, Quickshell.shellDir + "/scripts/accent.py", Quickshell.shellDir + "/scripts/greeter-sync.sh"]);
    }

    function random() {
        randomPending = true;
        resolve();
    }

    function resolve() {
        if (!currentKnown)
            return;
        if (resolveProc.running) {
            resolveProc.pending = true;
            return;
        }
        // Copied here, as a binding to images isn't updated yet in onImagesChanged
        resolveProc.paths = [current || link].concat(images);
        resolveProc.running = true;
    }

    // Folders and images can be symlinks, so the current image is recognised by its real path.
    // -m prints one for every argument, even a broken link, so they line up with the paths.
    Process {
        id: resolveProc

        property var paths: []
        property bool pending: false

        command: ["readlink", "-mz", "--"].concat(paths)
        stdout: StdioCollector { id: realPaths }
        onExited: code => {
            if (pending) {
                pending = false;
                root.resolve();
                return;
            }
            const wanted = root.randomPending;
            root.randomPending = false;
            if (code !== 0)
                return;
            const [currentReal, ...reals] = realPaths.text.split("\0");
            const list = paths.slice(1);
            if (!list.includes(root.current))
                root.current = list.find((p, i) => reals[i] === currentReal) ?? root.current;
            const choices = list.filter((p, i) => reals[i] !== currentReal);
            if (wanted && choices.length > 0)
                root.set(choices[Math.floor(Math.random() * choices.length)]);
        }
    }

    Instantiator {
        id: models
        model: root.dirs
        delegate: FolderListModel {
            required property string modelData
            folder: "file://" + modelData
            nameFilters: root.filters
            showDirs: false
            sortField: FolderListModel.Name
            onStatusChanged: {
                if (status !== FolderListModel.Ready)
                    return;
                root.rebuild();
                root.runStartupRandom();
            }
            onCountChanged: root.rebuild()
        }
    }

    Process {
        running: true
        command: ["readlink", "-f", root.link]
        stdout: StdioCollector {
            onStreamFinished: {
                root.current = text.trim();
                root.currentKnown = true;
                root.resolve();
                root.runStartupRandom();
            }
        }
    }

    IpcHandler {
        target: "wallpaper"
        function random(): void { root.random() }
        function set(path: string): void { root.set(path) }
    }
}

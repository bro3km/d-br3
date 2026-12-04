pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Pinned apps and folders of the dock (Dock.qml), saved in ~/.local/state/quickshell/dock.json as
// { "items": ["firefox", { "folder": "Folder", "apps": ["kitty", ...] }, ...] }, and the open
// windows from Niri.qml grouped by app. A missing or broken file gives the default pins.
Singleton {
    id: root

    readonly property var defaults: ["firefox", "org.gnome.Nautilus", "kitty", "spotify-launcher"]
    // Parsed file, null while it is missing or broken
    property var saved: null

    // Pins with installed desktop entries only. Filtered here and not on load, because the
    // entries load asynchronously and would drop every pin at startup. Only reassigned when
    // the result changes (the entry list changes many times while it loads).
    property var items: []

    function updateItems() {
        const out = [];
        if (DesktopEntries.applications.values.length > 0) {
            for (const it of saved ?? defaults) {
                if (typeof it === "string") {
                    if (known(it))
                        out.push(it);
                } else {
                    const apps = it.apps.filter(known);
                    if (apps.length > 0)
                        out.push({ folder: it.folder, apps: apps });
                }
            }
        }
        if (JSON.stringify(out) !== JSON.stringify(items))
            items = out;
    }

    onSavedChanged: updateItems()
    Component.onCompleted: updateItems()

    Connections {
        target: DesktopEntries.applications

        function onValuesChanged() {
            root.updateItems();
        }
    }
    // (V4 has no Array.flatMap)
    readonly property var pinnedIds: [].concat(...items.map(it => typeof it === "string" ? [it] : it.apps))

    // Open windows by app: key is the desktop entry id, or "app:" + app_id without an entry.
    // The app_id is only used as a lookup key and icon name, never in a command.
    readonly property var groups: {
        if (DesktopEntries.applications.values.length === 0)
            return {};
        // No prototype, so app ids like "constructor" are plain keys
        const ids = Object.create(null);
        const out = Object.create(null);
        for (const w of Niri.windows) {
            if (!(w.app_id in ids))
                ids[w.app_id] = w.app_id ? DesktopEntries.heuristicLookup(w.app_id)?.id ?? "" : "";
            const key = ids[w.app_id] || "app:" + w.app_id;
            if (!(key in out))
                out[key] = [];
            out[key].push(w);
        }
        for (const key in out)
            out[key].sort((a, b) => a.id - b.id);
        return out;
    }

    // Keys of running apps that aren't pinned, in the order they were opened. Only reassigned
    // when the list changes, so the dock doesn't rebuild its icons on every focus change.
    property var running: []

    function updateRunning() {
        const next = Object.keys(groups)
            .filter(key => !pinnedIds.includes(key))
            .sort((a, b) => groups[a][0].id - groups[b][0].id);
        if (next.join("\n") !== running.join("\n"))
            running = next;
    }

    onGroupsChanged: updateRunning()
    onPinnedIdsChanged: updateRunning()

    function known(id) {
        return !!DesktopEntries.byId(id);
    }

    // Desktop ids from the file: plain names only (the installed check comes in items)
    function validId(id) {
        return typeof id === "string" && /^[A-Za-z0-9._+-]{1,255}$/.test(id);
    }

    function parse(text) {
        const data = JSON.parse(text);
        if (!data || !Array.isArray(data.items))
            return null;
        const seen = new Set();
        const take = id => {
            if (!validId(id) || seen.has(id))
                return false;
            seen.add(id);
            return true;
        };
        const out = [];
        for (const it of data.items.slice(0, 200)) {
            if (typeof it === "string") {
                if (take(it))
                    out.push(it);
            } else if (it && typeof it.folder === "string" && Array.isArray(it.apps)) {
                const name = it.folder.trim().slice(0, 40);
                const apps = it.apps.slice(0, 200).filter(take);
                if (name && apps.length > 0 && !out.some(o => o.folder === name))
                    out.push({ folder: name, apps: apps });
            }
        }
        return out;
    }

    function save(list) {
        saved = list;
        file.setText(JSON.stringify({ items: list }, null, 2) + "\n");
    }

    function isPinned(id) {
        return pinnedIds.includes(id);
    }

    function pin(id) {
        if (known(id) && !isPinned(id))
            save(items.concat([id]));
    }

    function unpin(id) {
        const list = [];
        for (const it of items) {
            if (typeof it === "string") {
                if (it !== id)
                    list.push(it);
                continue;
            }
            const apps = it.apps.filter(a => a !== id);
            if (apps.length > 0)
                list.push({ folder: it.folder, apps: apps });
        }
        save(list);
    }

    function folderNames() {
        return items.filter(it => typeof it !== "string").map(it => it.folder);
    }

    function newFolderName() {
        const names = folderNames();
        let name = "Folder";
        for (let i = 2; names.includes(name); i++)
            name = "Folder " + i;
        return name;
    }

    // Moves the app into the named folder; an empty name makes a new folder in the app's place
    function addToFolder(id, name) {
        if (!known(id))
            return;
        const target = name || newFolderName();
        const list = [];
        let placed = false;
        for (const it of items) {
            if (it === id) {
                if (!name) {
                    list.push({ folder: target, apps: [id] });
                    placed = true;
                }
                continue;
            }
            if (typeof it === "string") {
                list.push(it);
                continue;
            }
            let apps = it.apps.filter(a => a !== id);
            if (it.folder === target) {
                apps = apps.concat([id]);
                placed = true;
            }
            if (apps.length > 0)
                list.push({ folder: it.folder, apps: apps });
        }
        if (!placed)
            list.push({ folder: target, apps: [id] });
        save(list);
    }

    // Takes the app out of its folder; it stays pinned right after the folder
    function removeFromFolder(id) {
        const list = [];
        for (const it of items) {
            if (typeof it === "string" || !it.apps.includes(id)) {
                list.push(it);
                continue;
            }
            const apps = it.apps.filter(a => a !== id);
            if (apps.length > 0)
                list.push({ folder: it.folder, apps: apps });
            list.push(id);
        }
        save(list);
    }

    // Focuses a window of the app (the next one on each click if it's already focused),
    // otherwise starts it
    function activate(entryId, windows) {
        if (windows.length > 0) {
            const cur = windows.findIndex(w => w.is_focused);
            const target = cur >= 0
                ? windows[(cur + 1) % windows.length]
                : windows.reduce((a, b) => b.focusTs > a.focusTs ? b : a);
            Niri.focusWindow(target.id);
        } else if (entryId) {
            DesktopEntries.byId(entryId)?.execute();
        }
    }

    // App grid: fuzzel through niri, like Super+Space (niri's environment, e.g. Flatpak apps)
    function openAppGrid() {
        Quickshell.execDetached(["niri", "msg", "action", "spawn", "--", "fuzzel"]);
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.local/state/quickshell/dock.json"
        atomicWrites: true
        // A missing file is normal (defaults), broken ones are reported in onLoaded
        printErrors: false
        onLoaded: {
            try {
                root.saved = root.parse(text());
            } catch (err) {
                root.saved = null;
                console.warn("dock.json unreadable, using the default pins:", err);
            }
        }
        onLoadFailed: root.saved = null
        onSaveFailed: err => console.warn("dock.json not saved, error", err)
    }
}

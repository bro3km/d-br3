pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

// Pinned tray apps (always in the bar, see Tray.qml), saved in ~/.local/state/quickshell/tray-pinned.json
// as a list of SystemTrayItem.id. A missing or broken file means no pins.
Singleton {
    id: root

    property var ids: []
    // True once the file is read (or missing/broken), before that ids is empty without meaning it
    property bool loaded: false

    function isPinned(id) {
        return ids.includes(id);
    }

    function toggle(id) {
        ids = isPinned(id) ? ids.filter(i => i !== id) : ids.concat([id]);
        file.setText(JSON.stringify(ids) + "\n");
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.local/state/quickshell/tray-pinned.json"
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const list = JSON.parse(text());
                root.ids = Array.isArray(list) ? list.filter(i => typeof i === "string") : [];
            } catch (err) {
                root.ids = [];
            }
            root.loaded = true;
        }
        onLoadFailed: {
            root.ids = [];
            root.loaded = true;
        }
        onSaveFailed: err => console.warn("tray-pinned.json not saved, error", err)
    }
}

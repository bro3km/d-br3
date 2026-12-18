import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Keybind list: reads the hotkey-overlay-title entries from niri's binds.kdl (under Hyprland the
// bind descriptions from `hyprctl -j binds`, see hypr/binds.lua), grouped by the "Category:"
// prefix of the titles. Typing filters, Esc closes.
// Toggle: qs ipc call keybinds toggle   (Super+#, F12)
Scope {
    id: root

    property bool open: false
    property var groups: []

    IpcHandler {
        target: "keybinds"
        function toggle(): void { root.open = !root.open }
        function open(): void { root.open = true }
        function close(): void { root.open = false }
    }

    FileView {
        // No file under Hyprland
        path: Niri.hyprland ? "" : Quickshell.env("HOME") + "/.config/niri/conf.d/binds.kdl"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.groups = root.group(root.parseKdl(text()))
    }

    // Hyprland: the binds are read on every opening (a config reload may have changed them)
    onOpenChanged: if (open && Niri.hyprland) hyprBinds.running = true

    Process {
        id: hyprBinds
        command: ["hyprctl", "-j", "binds"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.groups = root.group(root.parseHypr(JSON.parse(text)));
                } catch (err) {
                    console.warn("hyprctl binds parse error:", err);
                }
            }
        }
    }

    readonly property var icons: ({
        "Bar": "bar", "Shell": "shell", "System": "system", "Tools": "tools",
        "Media": "music", "Window": "window", "Column": "column", "Layout": "layout", "Workspace": "workspace",
        "Session": "power", "App": "app"
    })

    readonly property var keyNames: ({
        "Mod": "Super", "Ctrl": "Ctrl", "Shift": "Shift", "Alt": "Alt", "Return": "Enter",
        "Escape": "Esc", "Delete": "Del", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
        "BracketLeft": "[", "BracketRight": "]", "Semicolon": ";", "Apostrophe": "'", "Slash": "/",
        "Period": ".", "numbersign": "#", "WheelScrollUp": "Scroll ↑", "WheelScrollDown": "Scroll ↓",
        "XF86MonBrightnessUp": "Brightness ↑", "XF86MonBrightnessDown": "Brightness ↓",
        "XF86AudioRaiseVolume": "Vol +", "XF86AudioLowerVolume": "Vol −",
        "mouse_up": "Scroll ↑", "mouse_down": "Scroll ↓"
    })

    // Hyprland modifier bits (modmask) in the order niri's binds.kdl writes them
    readonly property var hyprMods: [[4, "Ctrl"], [64, "Mod"], [1, "Shift"], [8, "Alt"]]
    readonly property var hyprModKeys: ({
        "SUPER_L": "Mod", "SUPER_R": "Mod", "CONTROL_L": "Ctrl", "CONTROL_R": "Ctrl",
        "SHIFT_L": "Shift", "SHIFT_R": "Shift", "ALT_L": "Alt", "ALT_R": "Alt"
    })

    function keyName(k) {
        if (keyNames[k]) return keyNames[k];
        if (k.startsWith("KP_")) return "Num " + k.slice(3);
        return k.replace(/^XF86(Audio)?/, "");
    }

    // Binds with a title as { parts: ["Ctrl", "Mod", "T"], title }, in file order
    function parseKdl(src) {
        const out = [];
        for (const line of src.split("\n")) {
            const m = line.match(/^\s*([^\s\/{}]+)\s[^{]*hotkey-overlay-title="([^"]*)"/);
            if (m)
                out.push({ parts: m[1].split("+"), title: m[2] });
        }
        return out;
    }

    // The same from hyprctl's bind list: binds with a description, in config order
    function parseHypr(binds) {
        const out = [];
        for (const b of binds) {
            if (!b.has_description || typeof b.description !== "string" || !b.description
                    || typeof b.key !== "string" || !b.key)
                continue;
            const parts = hyprMods.filter(([bit]) => (b.modmask & bit) !== 0).map(([, name]) => name);
            // A modifier key on its own (Super released, SUPER_L) is shown only as its modifier
            if (!parts.includes(hyprModKeys[b.key.toUpperCase()]))
                parts.push(b.key);
            out.push({ parts, title: b.description });
        }
        return out;
    }

    function group(entries) {
        const groups = [], byName = {}, rows = {}, ranges = {};
        for (const e of entries) {
            const parts = e.parts;
            let title = e.title, cat = "Other", note = "";
            const c = title.indexOf(": ");
            if (c > 0) { cat = title.slice(0, c); title = title.slice(c + 2); }
            const p = title.match(/^(.*?)\s*\(([^)]*)\)$/);
            if (p) { title = p[1]; note = p[2]; }

            if (!byName[cat]) {
                byName[cat] = { name: cat, icon: icons[cat] || "keyboard", items: [] };
                groups.push(byName[cat]);
            }
            const caps = parts.map(keyName);

            // Workspace 1..10 binds become one row: "Go to 1–10"  Super 1 … 0
            const num = title.match(/\d+/);
            if (num && /^\d$/.test(parts[parts.length - 1])) {
                const id = cat + "|" + title.replace(/\d+/, "N") + "|" + parts.slice(0, -1).join("+");
                const r = ranges[id];
                if (r) {
                    r.row.title = r.template.replace("N", r.first + "–" + num[0]);
                    r.row.combos[0][caps.length - 1] = r.firstKey + " … " + caps[caps.length - 1];
                    continue;
                }
                const row = { title, note, combos: [caps] };
                ranges[id] = { row, template: title.replace(/\d+/, "N"), first: num[0], firstKey: caps[caps.length - 1] };
                byName[cat].items.push(row);
                continue;
            }

            // Same title twice (F12 and Super+#): one row with both combos
            const id = cat + "|" + title;
            if (rows[id]) { rows[id].combos.push(caps); continue; }
            rows[id] = { title, note, combos: [caps] };
            byName[cat].items.push(rows[id]);
        }
        return groups;
    }

    LazyLoader {
        id: loader

        // Stays loaded until the fold-back animation has ended (Reveal)
        property bool keep: false

        active: root.open || keep

        PanelWindow {
            id: win

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            // The dimming fades with the unfold
            color: Qt.rgba(0, 0, 0, 0.45 * reveal.progress)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-keybinds"

            readonly property string query: search.text.trim().toLowerCase()

            // Groups with only the rows that match the search
            readonly property var shown: {
                const q = query;
                const out = [];
                for (const grp of root.groups) {
                    const items = grp.items.filter(it => !q || (grp.name + " " + it.title + " " + it.note + " "
                        + it.combos.map(c => c.join(" ")).join(" ")).toLowerCase().includes(q));
                    if (items.length) out.push(Object.assign({}, grp, { items }));
                }
                return out;
            }

            // Masonry: each group goes into the shortest column
            readonly property var columns: {
                const n = Math.max(1, Math.floor((body.width + Theme.ps(14)) / Theme.ps(314)));
                const cols = [], heights = [];
                for (let i = 0; i < n; i++) { cols.push([]); heights.push(0); }
                for (const grp of shown) {
                    const i = heights.indexOf(Math.min(...heights));
                    cols[i].push(grp);
                    heights[i] += grp.items.length + 2;
                }
                return cols;
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            // Centred by its full size, so the top edge stays put while it unfolds
            Reveal {
                id: reveal
                x: (win.width - fullWidth) / 2
                y: (win.height - fullHeight) / 2
                open: root.open
                onAliveChanged: loader.keep = alive
            }

            Rectangle {
                id: card
                parent: reveal.holder
                width: Math.min(win.width - Theme.ps(80), Theme.ps(1500))
                // As tall as the content, scrolls only on small screens
                height: Math.min(win.height - Theme.ps(80), header.height + cols.height + Theme.ps(62))
                radius: Theme.radius
                color: Theme.surface

                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.ps(20)
                    spacing: Theme.ps(16)

                    RowLayout {
                        id: header
                        Layout.fillWidth: true
                        spacing: Theme.ps(10)

                        LineIcon { name: "keyboard"; color: Theme.accent; size: Theme.ps(22); anchors.verticalCenter: undefined }
                        Label { text: "Keybinds"; font.pixelSize: 15; font.weight: Font.Bold; anchors.verticalCenter: undefined }
                        Label {
                            Layout.fillWidth: true
                            anchors.verticalCenter: undefined
                            text: win.shown.reduce((n, grp) => n + grp.items.length, 0) + " shortcuts"
                            color: Theme.dimmed
                            font.pixelSize: 11
                        }

                        // Search field: focused on open, so typing filters right away
                        Rectangle {
                            Layout.preferredWidth: Theme.ps(260)
                            Layout.preferredHeight: Theme.ps(34)
                            radius: height / 2
                            color: Theme.card
                            border.color: search.text ? Theme.accent : "#505050"

                            LineIcon {
                                id: searchIcon
                                anchors.verticalCenter: parent.verticalCenter
                                x: Theme.ps(12)
                                name: "search"
                                color: Theme.dimmed
                            }
                            TextInput {
                                id: search
                                anchors.left: searchIcon.right
                                anchors.right: parent.right
                                anchors.leftMargin: Theme.ps(8)
                                anchors.rightMargin: Theme.ps(12)
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.foreground
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.accentFg
                                font.family: Theme.font
                                font.pixelSize: 11
                                clip: true
                                focus: true
                                Component.onCompleted: forceActiveFocus()
                                Keys.onEscapePressed: text ? text = "" : root.open = false

                                Label {
                                    visible: !search.text
                                    text: "Search…"
                                    color: Theme.dimmed
                                    font.pixelSize: 11
                                }
                            }
                        }

                        Pill {
                            implicitHeight: Theme.ps(24)
                            padding: Theme.ps(8)
                            color: hovered ? Qt.lighter(Theme.card, 1.3) : Theme.card
                            onClicked: root.open = false
                            LineIcon { name: "close" }
                        }
                    }

                    Flickable {
                        id: body
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: cols.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Row {
                            id: cols
                            width: body.width
                            spacing: Theme.ps(14)

                            Repeater {
                                model: win.columns

                                Column {
                                    required property var modelData
                                    width: (cols.width - cols.spacing * (win.columns.length - 1)) / win.columns.length
                                    spacing: Theme.ps(14)

                                    Repeater {
                                        model: parent.modelData
                                        delegate: group
                                    }
                                }
                            }
                        }

                        Label {
                            anchors.centerIn: parent
                            visible: win.shown.length === 0
                            text: "No keybind matches “" + search.text + "”"
                            textFormat: Text.PlainText
                            color: Theme.dimmed
                        }
                    }
                }
            }

            Component {
                id: group

                Rectangle {
                    required property var modelData
                    width: parent ? parent.width : 0
                    height: list.height + Theme.ps(24)
                    radius: Theme.radius
                    color: Theme.card

                    Column {
                        id: list
                        x: Theme.ps(14)
                        y: Theme.ps(12)
                        width: parent.width - Theme.ps(28)
                        spacing: 3

                        Row {
                            spacing: Theme.ps(8)
                            bottomPadding: 4
                            LineIcon { anchors.verticalCenter: parent.verticalCenter; name: modelData.icon; color: Theme.accent }
                            Label { text: modelData.name; textFormat: Text.PlainText; color: Theme.accent; font.weight: Font.Bold; font.pixelSize: 11 }
                        }

                        Repeater {
                            model: modelData.items

                            RowLayout {
                                required property var modelData
                                width: list.width
                                spacing: Theme.ps(10)

                                Column {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    Label {
                                        width: parent.width
                                        anchors.verticalCenter: undefined
                                        text: modelData.title
                                        textFormat: Text.PlainText
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        visible: modelData.note !== ""
                                        width: parent.width
                                        anchors.verticalCenter: undefined
                                        text: modelData.note
                                        textFormat: Text.PlainText
                                        color: Theme.dimmed
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                Row {
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 6

                                    Repeater {
                                        model: modelData.combos

                                        Row {
                                            required property var modelData
                                            required property int index
                                            spacing: 3

                                            Label {
                                                visible: index > 0
                                                text: "or"
                                                color: Theme.dimmed
                                                font.pixelSize: 10
                                                rightPadding: 3
                                            }
                                            Repeater {
                                                model: modelData
                                                KeyCap { required property string modelData; text: modelData }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component KeyCap: Rectangle {
        property alias text: label.text
        implicitWidth: Math.max(Theme.ps(22), label.implicitWidth + 10)
        implicitHeight: Theme.ps(22)
        radius: 6
        color: Qt.rgba(1, 1, 1, 0.07)

        // Darker bottom edge, like a key
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 1; rightMargin: 1 }
            height: 2
            radius: 6
            color: Qt.rgba(1, 1, 1, 0.12)
        }

        Text {
            id: label
            anchors.centerIn: parent
            textFormat: Text.PlainText
            color: Theme.foreground
            font.family: Theme.iconFont
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }
}

pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Shared colours and fonts: GNOME-style bar with the br3-dots fonts.
Singleton {
    readonly property color background: "#000000"
    readonly property color foreground: "#ffffff"
    readonly property color dimmed: Qt.rgba(1, 1, 1, 0.5)
    readonly property color hover: Qt.rgba(1, 1, 1, 0.15)
    readonly property color warning: "#f8e45c"
    readonly property color critical: "#ff7b63"
    readonly property color surface: "#000000"
    readonly property color card: "#1a1a1a"
    // Accent colour of the current wallpaper, same as the niri focus ring (scripts/accent.py)
    property color accent: "#D9BB4E"
    readonly property color accentFg: "#101010"
    readonly property color line: Qt.rgba(1, 1, 1, 0.15)

    readonly property string font: "Adwaita Sans"
    readonly property string iconFont: "JetBrainsMono Nerd Font"
    readonly property int fontSize: 14
    // Compact like Omarchy's waybar: 26 px bar, 12 px text and icons in the bar and the popups
    // (notifications keep fontSize)
    readonly property int barFontSize: 12
    readonly property int popupFontSize: 12
    readonly property int barHeight: 26
    // Popups and panels are 85 % of the former size: ps(n) scales a former pixel value
    function ps(n) {
        return Math.round(n * 0.85);
    }
    // The OSD is smaller still: 70 % of the former size, os(n) scales a former pixel value
    readonly property real osdScale: 0.7
    function os(n) {
        return Math.round(n * osdScale);
    }
    // Corner radius of menus and their cards, same as the kitty windows (niri geometry-corner-radius)
    readonly property int radius: 8

    FileView {
        // The login (greeter.qml) reads the copy in DBR3_STATE (scripts/greeter-sync.sh)
        path: (Quickshell.env("DBR3_STATE") || Quickshell.env("HOME") + "/.local/state/quickshell") + "/accent"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const hex = text().trim();
            if (/^#[0-9A-Fa-f]{6}$/.test(hex))
                accent = hex;
        }
    }
}

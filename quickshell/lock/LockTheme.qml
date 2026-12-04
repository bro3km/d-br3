pragma Singleton
// Colours, fonts and animations of the lock screen (layout from br3-dots, look of the kitty terminal: kitty/kitty.conf).
import QtQuick
import Quickshell
import qs

Singleton {
    readonly property bool dark: true

    // Neutral background as in the live lock screen
    readonly property color bg:       Theme.background
    // kitty: foreground, color1; the greys in between are mixed from color7 and color8
    readonly property color fg:       "#c8cbd6"
    readonly property color fg2:      "#a2a6b5"
    readonly property color fg3:      "#7c8194"
    // Password field fill, same as the live lock screen
    readonly property color surface2: "#141414"
    readonly property color accent:   Theme.accent
    readonly property color accentFg: Theme.accentFg
    readonly property color red:      "#e8708a"
    // kitty: cursor
    readonly property color cursor:   "#c8cbd6"

    // Rounded like the kitty windows (niri geometry-corner-radius)
    readonly property int radius: Theme.radius

    readonly property int animFast: 150
    readonly property int animNormal: 250
    readonly property var curve: [0.23, 1, 0.32, 1, 1, 1]

    readonly property color line: alpha(fg, 0.15)
    // Power menu buttons, neutral as in the live lock screen
    readonly property color card: "#141414"
    // kitty: background_opacity 0.85
    readonly property real glassOpacity: 0.85
    readonly property color glass: alpha(bg, glassOpacity)

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property string iconFont: Theme.iconFont

    function alpha(col, a) { return Qt.rgba(col.r, col.g, col.b, a) }
}

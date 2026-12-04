pragma Singleton
// Nerd Font icons (Material Design Icons) by name, same code points as br3-dots
import QtQuick
import Quickshell

Singleton {
    function g(cp) { return String.fromCodePoint(cp) }

    readonly property string power: g(0xf0425)
    readonly property string restart: g(0xf0709)
    readonly property string face: g(0xf0c7b)
    readonly property string lock: g(0xf033e)
    readonly property string music: g(0xf075a)
    readonly property string prev: g(0xf04ae)
    readonly property string play: g(0xf040a)
    readonly property string pause: g(0xf03e4)
    readonly property string next: g(0xf04ad)
}

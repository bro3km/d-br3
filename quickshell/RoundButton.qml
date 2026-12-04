import QtQuick

// Round icon button (headers and footer of the quick settings).
Pill {
    property alias icon: glyph.name
    property alias tint: glyph.color
    property alias glyph: glyph

    implicitWidth: Theme.ps(34)
    implicitHeight: Theme.ps(34)
    padding: 0

    LineIcon { id: glyph }
}

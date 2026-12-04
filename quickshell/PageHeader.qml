import QtQuick
import QtQuick.Layouts

// Header of a quick settings page (like br3-dots): back, title, search, on/off switch.
RowLayout {
    id: root

    property string title
    property bool active: false
    property bool searching: false
    // On/off switch on the right (not on the power mode page)
    property bool switchable: true

    signal back
    signal search
    signal toggled(bool value)

    Layout.fillWidth: true
    spacing: 5

    RoundButton {
        icon: "chevronLeft"
        onClicked: root.back()
    }
    Label {
        Layout.fillWidth: true
        anchors.verticalCenter: undefined
        text: root.title
        font.pixelSize: 14
        font.weight: Font.Bold
    }
    RoundButton {
        id: searchButton
        visible: root.active
        icon: "refresh"
        tint: root.searching ? Theme.accent : Theme.foreground
        onClicked: root.search()

        // Spins while searching
        RotationAnimation {
            target: searchButton.glyph
            property: "rotation"
            running: root.searching
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 1200
            onRunningChanged: if (!running) searchButton.glyph.rotation = 0
        }
    }
    Toggle {
        visible: root.switchable
        implicitWidth: Theme.ps(44)
        implicitHeight: Theme.ps(24)
        Layout.leftMargin: 3
        Layout.rightMargin: 5
        checked: root.active
        onToggled: v => root.toggled(v)
    }
}

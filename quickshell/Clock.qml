import Quickshell
import QtQuick

Pill {
    implicitHeight: Theme.barHeight - 6
    padding: 10

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Label {
        font.pixelSize: Theme.barFontSize
        text: Qt.formatDateTime(clock.date, "MMM d  HH:mm")
    }
}

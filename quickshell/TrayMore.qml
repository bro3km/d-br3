import QtQuick

// "+N" pill in the bar in front of the tray icons, N = icons behind it (Tray.qml). 18 px high, 7 px padding per side.
Rectangle {
    id: root

    property int count: 0

    signal clicked

    // Width for a count, so Tray.qml can reserve the space before the pill exists
    function widthFor(n) {
        return Math.ceil(plus.width + String(n).length * digit.width) + 14;
    }

    width: widthFor(count)
    height: 18
    radius: 9
    color: Theme.hover

    TextMetrics {
        id: plus
        font: label.font
        text: "+"
    }

    TextMetrics {
        id: digit
        font: label.font
        text: "8"
    }

    Label {
        id: label
        anchors.horizontalCenter: parent.horizontalCenter
        font.pixelSize: 10
        text: "+" + root.count
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.clicked()
    }
}

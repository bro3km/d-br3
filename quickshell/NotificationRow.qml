import QtQuick
import QtQuick.Layouts

// One entry of the notification panel (NotificationCenter.qml): icon, title, text (3 lines),
// "App · time". Click = default action (only while the notification is alive), X = remove.
Rectangle {
    id: root

    required property var entry
    required property var service

    signal activated

    implicitHeight: content.implicitHeight + Theme.ps(24)
    radius: Theme.radius
    color: Theme.card

    // Hover
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: Theme.hover
        opacity: rowMouse.containsMouse ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.entry.live ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (!root.entry.live)
                return;
            root.service.activate(root.entry);
            root.activated();
        }
    }

    RowLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Theme.ps(12)
        spacing: Theme.ps(12)

        NotificationAvatar {
            Layout.alignment: Qt.AlignTop
            size: Theme.ps(36)
            source: root.entry.icon
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Text {
                Layout.fillWidth: true
                text: root.service.plain(root.entry.summary)
                elide: Text.ElideRight
                // Critical: red title
                color: root.entry.critical ? Theme.critical : Theme.foreground
                font.family: Theme.font
                font.pixelSize: Theme.ps(Theme.fontSize)
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.service.plain(root.entry.body)
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Qt.rgba(1, 1, 1, 0.8)
                font.family: Theme.font
                font.pixelSize: Theme.ps(Theme.fontSize)
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: Theme.ps(2)
                text: (root.entry.appName ? root.entry.appName + " · " : "")
                    + Qt.formatDateTime(new Date(root.entry.time), "HH:mm")
                elide: Text.ElideRight
                color: Theme.dimmed
                font.family: Theme.font
                font.pixelSize: Theme.ps(12)
                textFormat: Text.PlainText
            }
        }

        // Remove this entry
        Item {
            Layout.alignment: Qt.AlignTop
            implicitWidth: Theme.ps(24)
            implicitHeight: Theme.ps(24)

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Theme.hover
                opacity: closeMouse.containsMouse ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
            LineIcon {
                anchors.centerIn: parent
                name: "close"
                size: Theme.ps(12)
                color: Theme.dimmed
            }
            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.service.remove(root.entry)
            }
        }
    }
}

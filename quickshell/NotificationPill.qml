pragma ComponentBehavior: Bound
import QtQuick

// Collapsed notification: one with icon, title and text in one line; several with
// overlapping icons and "N new". `head` is Notifications.head.
Item {
    id: root

    required property var head
    required property int count
    signal clicked(int button)

    readonly property bool multi: count > 1

    implicitWidth: row.implicitWidth + Theme.ps(20)
    implicitHeight: Theme.ps(36)

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => root.clicked(m.button)
    }

    Row {
        id: row
        x: Theme.ps(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.ps(10)

        // Icons overlap, the newest in front with a black ring
        Item {
            width: Theme.ps(24) + (stack.count - 1) * Theme.ps(16)
            height: Theme.ps(24)
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                id: stack
                model: root.multi ? root.head.icons : root.head.icons.slice(0, 1)

                Item {
                    required property int index
                    required property string modelData
                    x: index * Theme.ps(16)
                    z: -index
                    width: Theme.ps(24)
                    height: Theme.ps(24)

                    Rectangle {
                        anchors.fill: parent
                        visible: root.multi
                        radius: height / 2
                        color: Theme.background
                    }
                    NotificationAvatar {
                        anchors.centerIn: parent
                        size: root.multi ? Theme.ps(20) : Theme.ps(24)
                        source: parent.modelData
                    }
                }
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.multi
            text: root.count + " new"
            color: Theme.foreground
            font.family: Theme.font
            font.pixelSize: Theme.ps(Theme.fontSize)
            font.weight: Font.DemiBold
            textFormat: Text.PlainText
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.multi
            width: Math.min(implicitWidth, Theme.ps(160))
            text: root.head.title
            elide: Text.ElideRight
            color: Theme.foreground
            font.family: Theme.font
            font.pixelSize: Theme.ps(Theme.fontSize)
            font.weight: Font.DemiBold
            textFormat: Text.PlainText
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.multi && text !== ""
            width: Math.min(implicitWidth, Theme.ps(220))
            // One line: line breaks become spaces
            text: root.head.body.replace(/\s+/g, " ").trim()
            elide: Text.ElideRight
            color: Qt.rgba(1, 1, 1, 0.7)
            font.family: Theme.font
            font.pixelSize: Theme.ps(Theme.fontSize)
            textFormat: Text.PlainText
        }

        // Critical: red dot
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.head.critical
            width: Theme.ps(8)
            height: width
            radius: width / 2
            color: Theme.critical
        }
    }
}

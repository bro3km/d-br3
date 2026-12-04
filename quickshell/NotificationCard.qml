pragma ComponentBehavior: Bound
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

// One notification in the opened state: icon, title, "App · time", text (4 lines), action
// buttons and reply field. Click = default action and close, right click = close.
Item {
    id: root

    required property var notif
    required property var service
    property bool divider: false

    // Reply being typed: keeps the pill open
    readonly property bool editing: replyInput.activeFocus || replyInput.text !== ""
    readonly property var buttons: Array.from(notif.actions).filter(a => a.identifier !== "default")
    // Age at the time of opening, not updated while open
    readonly property string age: {
        const min = Math.floor((Date.now() - (service.arrived[notif.id] ?? Date.now())) / 60000);
        return min < 1 ? "now" : min < 60 ? min + " min" : Math.floor(min / 60) + " h";
    }

    implicitHeight: content.implicitHeight + Theme.ps(28)

    function activate() {
        const d = Array.from(notif.actions).find(a => a.identifier === "default");
        if (d) {
            d.invoke();
            if (notif.tracked)
                notif.dismiss();
        } else {
            notif.dismiss();
        }
    }

    function send() {
        const t = replyInput.text.trim();
        if (t === "")
            return;
        notif.sendInlineReply(t);
        replyInput.text = "";
    }

    // The click that opened the pill (or its double click) must not hit the card below it:
    // only a press that began a moment after the card appeared counts
    property real shownAt: 0
    // Set by NotificationWindow when the pill opens
    property real openedAt: 0
    onVisibleChanged: if (visible) shownAt = Date.now()
    // Already visible at creation: onVisibleChanged does not fire then
    Component.onCompleted: shownAt = Date.now()

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool armed: false
        // True while the pill was opened less than 300 ms ago (press and release are checked)
        function settling(): bool {
            return Date.now() - Math.max(root.shownAt, root.openedAt) < 300;
        }
        onPressed: armed = !settling()
        onCanceled: armed = false
        onClicked: m => {
            if (!armed || settling())
                return;
            armed = false;
            if (m.button === Qt.RightButton)
                root.notif.dismiss();
            else
                root.activate();
        }
    }

    Rectangle {
        visible: root.divider
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.ps(14)
        anchors.rightMargin: Theme.ps(14)
        height: 1
        color: Qt.rgba(1, 1, 1, 0.1)
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Theme.ps(14)
        spacing: Theme.ps(10)

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.ps(12)

            NotificationAvatar {
                Layout.alignment: Qt.AlignTop
                size: Theme.ps(40)
                source: root.service.iconSource(root.notif)
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.ps(8)

                    Text {
                        Layout.fillWidth: true
                        text: root.service.plain(root.notif.summary)
                        elide: Text.ElideRight
                        // Critical: red title
                        color: root.notif.urgency === NotificationUrgency.Critical ? Theme.critical : Theme.foreground
                        font.family: Theme.font
                        font.pixelSize: Theme.ps(Theme.fontSize)
                        font.weight: Font.DemiBold
                        textFormat: Text.PlainText
                    }
                    Text {
                        Layout.maximumWidth: Theme.ps(140)
                        text: (root.notif.appName ? root.notif.appName + " · " : "") + root.age
                        elide: Text.ElideRight
                        color: Theme.dimmed
                        font.family: Theme.font
                        font.pixelSize: Theme.ps(12)
                        textFormat: Text.PlainText
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.service.plain(root.notif.body)
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    color: Qt.rgba(1, 1, 1, 0.8)
                    font.family: Theme.font
                    font.pixelSize: Theme.ps(Theme.fontSize)
                    textFormat: Text.PlainText
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.buttons.length > 0
            spacing: Theme.ps(6)

            Repeater {
                model: root.buttons

                NotificationButton {
                    required property var modelData
                    label: modelData.text
                    onClicked: modelData.invoke()
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.notif.hasInlineReply
            spacing: Theme.ps(6)

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Theme.ps(32)
                radius: height / 2
                color: Theme.card
                border.color: replyInput.activeFocus ? Theme.accent : "transparent"

                TextInput {
                    id: replyInput
                    anchors.fill: parent
                    anchors.leftMargin: Theme.ps(12)
                    anchors.rightMargin: Theme.ps(12)
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.foreground
                    font.family: Theme.font
                    font.pixelSize: Theme.ps(13)
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentFg
                    selectByMouse: true
                    clip: true
                    onAccepted: root.send()
                    Keys.onEscapePressed: {
                        text = "";
                        focus = false;
                    }
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.ps(12)
                    anchors.verticalCenter: parent.verticalCenter
                    visible: replyInput.text === ""
                    text: root.notif.inlineReplyPlaceholder || "Reply …"
                    color: Theme.dimmed
                    font.family: Theme.font
                    font.pixelSize: Theme.ps(13)
                    textFormat: Text.PlainText
                }
            }

            Rectangle {
                implicitWidth: Theme.ps(32)
                implicitHeight: Theme.ps(32)
                radius: height / 2
                color: sendMouse.containsMouse ? Qt.lighter(Theme.accent, 1.1) : Theme.accent
                opacity: replyInput.text.trim() !== "" ? 1 : 0.4

                LineIcon {
                    anchors.centerIn: parent
                    name: "send"
                    size: Theme.ps(14)
                    color: Theme.accentFg
                }
                MouseArea {
                    id: sendMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.send()
                }
            }
        }
    }
}

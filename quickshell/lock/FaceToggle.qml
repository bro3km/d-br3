// Face unlock on/off (F8, only while unlocked: the niri bind has no allow-when-locked).
// Turning it on asks for the password (PAM, pam/lock), turning it off doesn't. See Face.qml.
// Toggle: qs ipc call face toggle
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs

Scope {
    id: root

    property bool open: false
    property bool busy: false
    property string error: ""
    // What confirming does: turn it on when it is off and the other way round
    readonly property bool turnOn: !Face.enabled

    onOpenChanged: {
        error = "";
        if (open)
            Face.refresh();
        else if (pam.active)
            pam.abort();
    }

    function confirm(password) {
        // Turning it off only makes the lock screen stricter: no password needed
        if (!turnOn) {
            Face.set(false);
            open = false;
            return;
        }
        if (busy || password === "" || !Face.installed)
            return;
        busy = true;
        error = "";
        pam.password = password;
        if (!pam.start()) { busy = false; error = "Could not check the password" }
    }

    IpcHandler {
        target: "face"
        function toggle(): void { root.open = !root.open }
    }

    PamContext {
        id: pam
        property string password
        configDirectory: "pam"
        config: "lock"
        onPamMessage: if (responseRequired) respond(password)
        onCompleted: result => {
            password = "";
            root.busy = false;
            if (result === PamResult.Success) {
                Face.set(root.turnOn);
                root.open = false;
            } else {
                root.error = "Wrong password";
            }
        }
        onError: {
            password = "";
            root.busy = false;
            root.error = "Could not check the password";
        }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: Qt.rgba(0, 0, 0, 0.35)
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            WlrLayershell.namespace: "quickshell-face"

            // Click outside the card closes
            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: 380
                height: content.implicitHeight + 48
                radius: Theme.radius + 6
                color: "#000000"
                border.color: Theme.line

                opacity: 0
                scale: 0.96
                Component.onCompleted: { opacity = 1; scale = 1 }
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                // Swallow clicks so they don't close the dialog
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: content
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 24
                    spacing: 14

                    Ico {
                        Layout.alignment: Qt.AlignHCenter
                        icon: Icons.face
                        size: 40
                        color: Theme.accent
                    }
                    Txt {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.turnOn ? "Turn on face unlock?" : "Turn off face unlock?"
                        font.pixelSize: 16
                        font.bold: true
                    }
                    Txt {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                        color: LockTheme.fg3
                        text: root.turnOn && !Face.installed
                            ? "Howdy is not installed yet: yay -S howdy-git, then sudo howdy add"
                            : root.turnOn
                            ? "The lock screen looks for your face with the IR camera. The password keeps working."
                            : "The IR camera stays off on the lock screen and the login."
                    }
                    // Without the password field (turning off): Enter confirms, Esc cancels
                    Item {
                        visible: !root.turnOn
                        focus: !root.turnOn
                        Keys.onReturnPressed: root.confirm("")
                        Keys.onEnterPressed: root.confirm("")
                        Keys.onEscapePressed: root.open = false
                        Component.onCompleted: if (!root.turnOn) Qt.callLater(() => forceActiveFocus())
                    }
                    Field {
                        id: pw
                        visible: root.turnOn
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        implicitHeight: 42
                        password: true
                        icon: Icons.lock
                        enabled: !root.busy
                        placeholder: root.busy ? "Checking …" : "Password"
                        border.color: root.error !== "" ? LockTheme.red : input.activeFocus ? LockTheme.accent : LockTheme.line
                        onAccepted: t => { root.confirm(t); text = "" }
                        input.Keys.onEscapePressed: root.open = false
                        Component.onCompleted: if (root.turnOn) Qt.callLater(() => input.forceActiveFocus())
                    }
                    Txt {
                        Layout.alignment: Qt.AlignHCenter
                        visible: root.error !== ""
                        text: root.error
                        color: LockTheme.red
                        font.pixelSize: 12
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Pill {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Theme.radius
                            color: hovered ? Qt.lighter(Theme.card, 1.3) : Theme.card
                            onClicked: root.open = false
                            Label { text: "Cancel" }
                        }
                        Pill {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Theme.radius
                            opacity: root.turnOn && !Face.installed ? 0.4 : 1
                            color: hovered ? Qt.lighter(Theme.accent, 1.1) : Theme.accent
                            onClicked: { root.confirm(pw.text); pw.text = "" }
                            Label { text: root.turnOn ? "Turn on" : "Turn off"; color: Theme.accentFg; font.weight: Font.Bold }
                        }
                    }
                }
            }
        }
    }
}

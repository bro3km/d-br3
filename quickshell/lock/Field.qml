// Text input with a block cursor like kitty (not blinking)
import QtQuick

Rectangle {
    id: root
    property alias text: input.text
    property alias input: input
    property string placeholder: ""
    property color placeholderColor: LockTheme.fg3
    property string icon: ""
    property bool password: false
    signal accepted(string text)
    signal edited(string text)

    implicitHeight: 34
    implicitWidth: 220
    radius: Math.min(height / 2, LockTheme.radius)
    color: LockTheme.surface2
    border.width: 1
    border.color: input.activeFocus ? LockTheme.accent : LockTheme.line

    Ico {
        visible: root.icon !== ""
        icon: root.icon
        size: 15
        color: LockTheme.fg3
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
    }
    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: root.icon !== "" ? 34 : 14
        anchors.rightMargin: 14
        verticalAlignment: TextInput.AlignVCenter
        color: LockTheme.fg
        selectionColor: LockTheme.accent
        selectedTextColor: LockTheme.accentFg
        font.family: LockTheme.font
        font.pixelSize: 13
        clip: true
        echoMode: root.password ? TextInput.Password : TextInput.Normal
        onAccepted: root.accepted(text)
        onTextEdited: root.edited(text)
        // Block one character wide (monospace font); a custom cursor doesn't blink
        cursorDelegate: Rectangle {
            width: Math.round(input.font.pixelSize * 0.6)
            color: LockTheme.cursor
            visible: input.cursorVisible
        }
        // Too long for the field: cut off with "…" (Txt elides)
        Txt {
            anchors.fill: parent
            // Next to the cursor block, not under it
            anchors.leftMargin: input.cursorVisible ? Math.round(input.font.pixelSize * 0.6) + 4 : 0
            text: root.placeholder
            color: root.placeholderColor
            visible: !input.text && !input.preeditText
        }
    }
}

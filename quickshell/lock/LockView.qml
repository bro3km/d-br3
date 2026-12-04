// Look of the lock screen, shared by the lock screen (Lock.qml) and the login (greeter.qml):
// blurred wallpaper, and on the main screen the widgets (grid of cards: clock, system, music, login) with
// the login card content (smiley with face unlock, user, password with the status as placeholder; power buttons only if set).
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs

Item {
    id: root
    // Image shown blurred in the background (empty: just the base colour)
    property string wallpaper: ""
    property string user: ""
    // Widgets only on the main screen, the others show just the background
    property bool main: true
    property bool busy: false
    property string error: ""
    // Face unlock: on, and its state: "" (idle), "scanning", "failed", "stopped" (no scans left) or "ok"
    // (recognized; set right before unlocking, so it shows only while that happens anyway)
    property bool faceOn: false
    property string face: ""
    // Power buttons in the login card ("reboot", "shutdown"): only the login has them, the lock screen none
    property var power: []
    signal submitted(string password)
    // Mouse movement or typing (starts face unlock)
    signal activity()

    readonly property bool faceFailed: face === "failed" || face === "stopped"

    Image {
        id: wallpaper
        anchors.fill: parent
        // Decoded at screen size: the images are up to 6000 px wide and blurred anyway
        source: root.wallpaper !== "" && width > 0 ? "file://" + root.wallpaper : ""
        sourceSize.width: width
        sourceSize.height: height
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        visible: false
    }
    // Strongly blurred, so only the colours of the wallpaper remain
    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 64
        blurMultiplier: 0.5
    }
    // Much stronger blur of the same image for the cards (like niri's blur behind kitty). Never shown itself
    // (like the wallpaper image above): each card's ShaderEffectSource still renders it and cuts out its part.
    // The cards only exist on the main screen, so on the others nothing renders it and it costs no GPU time
    MultiEffect {
        id: strongBlur
        anchors.fill: parent
        visible: false
        source: wallpaper
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 64
        blurMultiplier: 1
    }
    Rectangle { anchors.fill: parent; color: "#66000000" }
    // Passive, doesn't take clicks or hover. Movement also shows the mouse pointer for a while
    HoverHandler {
        onPointChanged: {
            pointerTimer.restart();
            root.activity();
        }
    }
    // Pointer hidden until the mouse moves, and again 3 s after it stops (runs only after movement)
    Timer { id: pointerTimer; interval: 3000 }

    Loader {
        id: boxes
        anchors.fill: parent
        active: root.main
        sourceComponent: Widgets {
            id: widgets
            backdrop: strongBlur

            // Login card: centred column, power tiles (login only) under the password field.
            // Stays the same item when the card moves (music on/off), so the field keeps focus and text
            Item {
                Layout.fillWidth: true
                implicitHeight: login.implicitHeight

                ColumnLayout {
                    id: login
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    // Smile while scanning, happy when recognized, confused when not. Hidden (and takes
                    // no space) when face unlock is off
                    Smiley {
                        id: smiley
                        visible: root.faceOn
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 34
                        implicitHeight: implicitWidth
                        stroke: width / 12
                        mood: root.face === "ok" ? "happy" : root.faceFailed ? "confused" : "smile"
                        color: root.faceFailed ? "#b8b4bc" : LockTheme.accent
                        pulse: root.faceOn && root.face === "scanning"
                        Connections {
                            target: root
                            function onFaceChanged() { if (root.faceOn && root.faceFailed) smiley.shake() }
                        }
                    }
                    Txt {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: root.faceOn ? 10 : 0
                        Layout.maximumWidth: login.width
                        text: root.user
                        color: LockTheme.fg
                        font.pixelSize: 14
                    }
                    // Status as placeholder: checking first, then the password error, otherwise what face
                    // unlock is doing. Full width in the narrow card (music), so the status fits; the share
                    // animates with the card instead of the width, which already follows the card
                    Field {
                        id: field
                        property real share: widgets.music ? 1 : 0.9
                        Behavior on share { Anim { duration: LockTheme.animNormal } }
                        Layout.alignment: Qt.AlignHCenter
                        // A bit closer with the power tiles below, so all fits into the card
                        Layout.topMargin: powerMenu.visible ? 8 : 14
                        Layout.preferredWidth: login.width * share
                        implicitHeight: 40
                        color: "#161314"
                        password: true
                        enabled: !root.busy
                        placeholder: root.busy ? "Checking …"
                            : root.error !== "" ? root.error
                            : !root.faceOn ? "Password"
                            : root.face === "ok" ? "Welcome back"
                            : root.faceFailed ? "Not recognized"
                            : "Look at the camera"
                        placeholderColor: !root.busy && root.error !== "" ? LockTheme.red : LockTheme.fg3
                        border.color: root.error !== "" ? LockTheme.red
                            : root.faceOn && root.face === "ok" ? LockTheme.accent
                            : root.faceOn && root.faceFailed ? LockTheme.line
                            : input.activeFocus ? LockTheme.alpha(LockTheme.accent, 0.7) : LockTheme.line
                        onAccepted: t => { root.submitted(t); text = "" }
                        onEdited: root.activity()
                        input.Keys.onEscapePressed: text = ""
                        Component.onCompleted: Qt.callLater(() => input.forceActiveFocus())
                    }
                    // Compact tiles in the middle, never wider than the password field. Not created at all
                    // without power buttons (lock screen), so nothing there can run them; hidden, it takes no space either
                    Loader {
                        id: powerMenu
                        visible: active
                        active: root.power.length > 0
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 8
                        Layout.maximumWidth: field.width
                        sourceComponent: PowerMenu { actions: root.power }
                    }
                }
            }
        }
    }

    // On top of everything: hides the pointer while the mouse rests. Otherwise it sets no shape at all
    // (undefined resets it), so the buttons below show their hand. Takes no clicks, hover or wheel,
    // so the buttons and the HoverHandler above keep working
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: pointerTimer.running ? undefined : Qt.BlankCursor
    }
}

//@ pragma UseQApplication
// Login screen for greetd, looks like the lock screen (lock/LockView.qml): clock, system,
// password + restart/shut down buttons, face unlock (Howdy, if switched on with F8).
// Started by greetd through niri (greeter/niri.kdl) as the greeter user, which can't read the
// home folder: wallpaper, accent colour, face unlock and user name come from DBR3_STATE
// (/var/lib/d-br3-greeter, kept up to date by scripts/greeter-sync.sh).
// The PAM conversation (greeter/setup.sh: /etc/pam.d/greetd) runs Howdy first when face unlock
// is on, then asks for the password.
// Session: a pill at the bottom of the main screen switches between niri (default) and Hyprland.
// Fixed list (root.sessions), nothing read from .desktop files; the choice isn't saved, every
// start begins with niri.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import qs.lock

ShellRoot {
    id: root

    readonly property string stateDir: Quickshell.env("DBR3_STATE") || "/var/lib/d-br3-greeter"
    property string user: ""
    property bool busy: false
    property string error: ""
    // Shown instead of a silent hang when the user file is missing, empty or invalid
    property string userError: ""
    // Face unlock: "" (idle), "scanning", "failed", "stopped" (no scans left) or "ok" (recognized, starting)
    property string face: ""
    // Face scans so far; after the 2nd failed one, mouse movement doesn't scan again
    property int faceTries: 0
    // Password typed before greetd asked for it (while the face scan runs)
    property string pending: ""
    property bool prompted: false
    // Sessions to start, fixed commands and environment, nothing from outside goes into them.
    // Icons: Nerd Font view-column (Material Design Icons) and the Hyprland logo (Font Logos)
    readonly property var sessions: [
        { name: "niri", icon: String.fromCodePoint(0xf056d), argv: ["niri-session"], env: [] },
        { name: "Hyprland", icon: String.fromCodePoint(0xf359), argv: ["/usr/bin/start-hyprland"],
          env: ["XDG_SESSION_TYPE=wayland", "XDG_CURRENT_DESKTOP=Hyprland", "XDG_SESSION_DESKTOP=Hyprland"] }
    ]
    // Index into sessions, 0 (niri) on every start
    property int session: 0

    function start() {
        if (user === "" || !Greetd.available) return;
        prompted = false;
        face = Face.enabled && Face.installed ? "scanning" : "";
        if (face === "scanning") faceTries++;
        Greetd.createSession(user);
    }
    function submit(password) {
        if (busy || password === "") return;
        if (!Greetd.available) { error = "Preview: greetd is not running"; return; }
        // No valid user: keep the message instead of waiting for a session that never comes
        if (user === "") { error = userError; return; }
        error = "";
        busy = true;
        if (prompted) { prompted = false; Greetd.respond(password); }
        else pending = password;
    }
    function nextSession() {
        if (busy) return;
        session = (session + 1) % sessions.length;
    }

    // Only the first line, and only a valid user name goes to greetd
    function setUser(raw) {
        const name = raw.split("\n")[0].trim();
        if (!/^[a-z_][a-z0-9_-]*\$?$/.test(name)) {
            user = "";
            userError = name === "" ? "No login user set up" : "Invalid login user name";
            error = userError;
            return;
        }
        user = name;
        userError = "";
        Face.refresh();
        startTimer.restart();
    }

    // User to log in, written by greeter/setup.sh
    FileView {
        path: root.stateDir + "/user"
        onLoaded: root.setUser(text())
        onLoadFailed: root.setUser("")
    }
    // Face.refresh() reads the face unlock state first
    Timer { id: startTimer; interval: 300; onTriggered: root.start() }
    // Pause after a failed attempt before mouse movement scans again
    Timer { id: faceCooldown; interval: 3000 }
    Timer { id: retryTimer; interval: 1500; onTriggered: root.start() }

    Connections {
        target: Greetd
        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (error && !responseRequired)
                root.error = message;
            if (!responseRequired) return;
            // Asked for the password: the face scan (if any) didn't work
            if (root.face === "scanning") { root.face = root.faceTries >= 2 ? "stopped" : "failed"; faceCooldown.restart(); }
            if (root.pending !== "") { Greetd.respond(root.pending); root.pending = ""; }
            else { root.prompted = true; root.busy = false; }
        }
        function onAuthFailure(message) {
            root.busy = false;
            root.pending = "";
            root.error = "Wrong password";
            root.start();
        }
        function onReadyToLaunch() {
            // Still scanning means Howdy let us in: "ok" only for the moment the start takes anyway
            root.face = root.face === "scanning" ? "ok" : "";
            // quit: the greeter exits, niri quits after it (greeter/niri.kdl), greetd starts the session
            const s = root.sessions[root.session] ?? root.sessions[0];
            Greetd.launch(s.argv, s.env, true);
        }
        function onError(error) {
            root.busy = false;
            root.pending = "";
            root.error = error;
            retryTimer.restart();
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            // Widgets only on the focused screen, the others show just the background
            readonly property bool main: Quickshell.screens.length === 1
                || modelData.name === (Niri.focusedOutput || Quickshell.screens[0]?.name)

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: LockTheme.bg
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell-greeter"

            LockView {
                anchors.fill: parent
                main: win.main
                wallpaper: root.stateDir + "/wallpaper.jpg"
                user: root.user
                busy: root.busy
                error: root.error
                faceOn: Face.enabled && Face.installed
                face: root.face
                power: ["reboot", "shutdown"]
                onSubmitted: password => root.submit(password)
                // Mouse movement scans the face again (cancels the waiting password prompt)
                onActivity: {
                    if (root.face !== "failed" || faceCooldown.running || root.busy || !Greetd.available) return;
                    Greetd.cancelSession();
                    root.face = "scanning";
                    startTimer.restart();
                }
            }

            // Session pill, bottom centre of the main screen: a click switches to the next session.
            // Locked while the password is checked. Mouse only, never takes the keyboard focus,
            // so it stays in the password field
            Rectangle {
                id: sessionPill
                readonly property bool hovered: sessionArea.containsMouse
                visible: win.main
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 24
                implicitWidth: sessionRow.implicitWidth + 28
                implicitHeight: 32
                radius: height / 2
                color: hovered ? Qt.tint(LockTheme.card, LockTheme.alpha(LockTheme.fg, 0.15)) : LockTheme.card
                opacity: root.busy ? 0.5 : 1
                Behavior on color { CAnim {} }
                Behavior on opacity { Anim {} }
                Behavior on implicitWidth { Anim { duration: LockTheme.animNormal } }

                Row {
                    id: sessionRow
                    anchors.centerIn: parent
                    spacing: 8
                    Ico {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: root.sessions[root.session].icon
                        size: 16
                        color: sessionPill.hovered ? LockTheme.accent : LockTheme.fg2
                        Behavior on color { CAnim {} }
                    }
                    Txt {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.sessions[root.session].name
                        color: sessionPill.hovered ? LockTheme.fg : LockTheme.fg2
                        Behavior on color { CAnim {} }
                    }
                }
                MouseArea {
                    id: sessionArea
                    anchors.fill: parent
                    enabled: !root.busy
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.nextSession()
                }
            }
        }
    }
}

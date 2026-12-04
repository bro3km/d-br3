pragma Singleton
// Face unlock on the lock screen (Howdy with the IR camera): on while the marker file exists.
// Switched with F8 (FaceToggle.qml, asks for the password), used by Lock.qml (pam/face).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    // The login (greeter.qml) reads the copy in DBR3_STATE (scripts/greeter-sync.sh)
    readonly property string flag: (Quickshell.env("DBR3_STATE") || Quickshell.env("HOME") + "/.local/state/quickshell") + "/face-unlock"
    property bool enabled: false
    // Howdy's PAM module is installed (yay -S howdy-git)
    property bool installed: false

    function set(on) {
        setProc.command = on
            ? ["sh", "-c", 'mkdir -p "$(dirname "$1")" && touch "$1"', "sh", flag]
            : ["rm", "-f", flag];
        setProc.running = true;
    }
    function refresh() {
        file.reload();
        checkProc.running = true;
    }

    FileView {
        id: file
        path: root.flag
        printErrors: false
        onLoaded: root.enabled = true
        onLoadFailed: root.enabled = false
    }

    Process {
        id: setProc
        onExited: {
            file.reload();
            Quickshell.execDetached(["sh", Quickshell.shellDir + "/scripts/greeter-sync.sh"]);
        }
    }

    Process {
        id: checkProc
        running: true
        command: ["sh", "-c", "ls /usr/lib/security/pam_howdy.so /lib/security/pam_howdy.so 2>/dev/null | head -n 1"]
        stdout: StdioCollector {
            onStreamFinished: root.installed = text.trim() !== ""
        }
    }
}

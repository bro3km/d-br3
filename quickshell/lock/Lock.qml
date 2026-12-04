// Lock screen (from br3-dots): clock, system, music and the login card, no power buttons (look: LockView.qml).
// Secure via ext-session-lock (the compositor shows only this surface), PAM checks the password (pam/lock).
// $XDG_RUNTIME_DIR/quickshell-locked remembers the lock: if the shell restarts (crash,
// Ctrl+Super+R), it locks again right away. To lock: lock/lock.sh
// The marker means locked unless it starts with "unlocked" (empty counts as locked). It is never
// deleted: an rm runs asynchronously and could remove the marker of the next lock.
// Face unlock (Howdy, pam/face) when switched on with F8 (Face.qml): scans when locking and
// again on mouse movement or typing, at most 2 times per lock; the password always works.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import qs

Scope {
    id: root
    readonly property string flag: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-locked"
    property bool busy: false
    property string error: ""
    // Current wallpaper (the image swaybg is showing), looked up again on every lock
    property string wallpaper: ""
    // Face unlock: "" (idle), "scanning", "failed", "stopped" (no scans left) or "ok" (recognized, unlocking)
    property string face: ""
    // Face scans since locking; after the 2nd failed one it stops scanning
    property int faceTries: 0

    function lock() {
        // Marker first and synchronously (blockWrites), so a crash right after locking
        // still locks again on restart. Lock even if writing it fails.
        writeMarker("locked");
        persist.locked = true;
        // No hot reload while locked: quickshell 0.3.2 does not take over the old lock surfaces then,
        // and niri ends qs for a second one per output. Changes load with the next one after unlocking.
        Quickshell.watchFiles = false;
        error = "";
        face = "";
        faceTries = 0;
        wallpaperProc.running = true;
        sessionLock.locked = true;
        Face.refresh();
        faceStart.restart();
    }
    function unlock() {
        if (facePam.active) facePam.abort();
        // face is left as it is ("ok" stays visible while the lock goes away); lock() resets it
        sessionLock.locked = false;
        persist.locked = false;
        // Only after unlocking: a crash before this leaves the marker, so it locks again (fail-closed).
        // Synchronously, so a reload or restart right after this stays unlocked.
        writeMarker("unlocked");
        Quickshell.watchFiles = true;
    }
    // setText() skips text it already has, so every write is different
    function writeMarker(state) {
        flagFile.setText(`${state} ${Date.now()} ${Math.random()}\n`);
    }
    function tryFace() {
        if (!sessionLock.locked || !Face.enabled || !Face.installed || facePam.active || faceCooldown.running || faceTries >= 2) return;
        faceTries++;
        face = "scanning";
        if (!facePam.start()) faceFailed();
    }
    function faceFailed() {
        face = faceTries >= 2 ? "stopped" : "failed";
        faceCooldown.restart();
    }
    function tryUnlock(password) {
        if (busy || password === "") return;
        busy = true;
        error = "";
        pam.password = password;
        if (!pam.start()) { busy = false; error = "Could not check the password" }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { root.lock() }
        // True once the compositor shows only the lock screen (lock.sh --wait polls it)
        function isLocked(): bool { return sessionLock.secure }
    }

    // Path after -i/--image from swaybg's command line (via /proc, so spaces in the path work)
    Process {
        id: wallpaperProc
        command: ["sh", "-c", 'for p in $(pgrep -x swaybg); do tr "\\0" "\\n" < /proc/$p/cmdline | sed -n "/^\\(-i\\|--image\\)$/{n;p;q}"; done | head -n 1 | xargs -r -d "\\n" readlink -f']
        stdout: StdioCollector {
            onStreamFinished: root.wallpaper = text.trim()
        }
    }

    // The marker. Not preloaded: text() reads it at that moment and reports through loaded/loadFailed
    // before it returns. Writes block until they are on disk.
    FileView {
        id: flagFile
        property bool found: false
        path: root.flag
        preload: false
        printErrors: false
        blockLoading: true
        blockWrites: true
        onLoaded: found = true
        // Unreadable is not missing: lock
        onLoadFailed: err => found = err !== FileViewError.FileNotFound
        onSaveFailed: err => console.warn("Could not write the lock marker:", FileViewError.toString(err))
    }
    // On start and reload: locked before the reload or marker says locked → lock (also turns hot
    // reload off again, every load turns it on). Has to stay above WlSessionLock: that one unlocks
    // when it is reloaded without locked set, and children are reloaded in this order.
    PersistentProperties {
        id: persist
        property bool locked: false
        onLoaded: {
            const marker = flagFile.text();
            if (locked || (flagFile.found && !marker.startsWith("unlocked"))) root.lock();
        }
    }

    // Idle (no input; video playback etc. inhibits it): lock after 2 min, screens off after 8.
    // Any input turns the screens back on.
    IdleMonitor {
        timeout: 120
        onIsIdleChanged: if (isIdle && !sessionLock.locked) root.lock()
    }
    IdleMonitor {
        timeout: 480
        onIsIdleChanged: if (isIdle) Quickshell.execDetached(["niri", "msg", "action", "power-off-monitors"])
    }

    // After locking, once Face.refresh() has read the state
    Timer { id: faceStart; interval: 500; onTriggered: root.tryFace() }
    // Pause after a failed scan, so mouse movement doesn't keep the camera on
    Timer { id: faceCooldown; interval: 3000 }

    PamContext {
        id: facePam
        configDirectory: "pam"
        config: "face"
        onPamMessage: if (responseRequired) respond("")
        onCompleted: result => {
            // "ok" only for the moment the unlock takes anyway, nothing waits for it
            if (result === PamResult.Success) { root.face = "ok"; root.unlock(); return; }
            root.faceFailed();
        }
        onError: root.faceFailed()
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
            if (result === PamResult.Success) root.unlock();
            else root.error = "Wrong password";
        }
        onError: {
            password = "";
            root.busy = false;
            root.error = "Could not check the password";
        }
    }

    WlSessionLock {
        id: sessionLock

        WlSessionLockSurface {
            id: surface
            color: LockTheme.bg
            // Widgets only on the focused screen, the others show just the background
            readonly property bool main: Quickshell.screens.length === 1
                || screen?.name === (Niri.focusedOutput || Quickshell.screens[0]?.name)

            LockView {
                anchors.fill: parent
                main: surface.main
                wallpaper: root.wallpaper
                user: Quickshell.env("USER") ?? ""
                busy: root.busy
                error: root.error
                faceOn: Face.enabled
                face: root.face
                onSubmitted: password => root.tryUnlock(password)
                onActivity: root.tryFace()
            }
        }
    }
}

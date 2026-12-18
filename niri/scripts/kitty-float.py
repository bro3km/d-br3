#!/usr/bin/env python3
# kitty opens floating and centred via the window rule in window-rules.kdl.
# As soon as more windows appear, it is tiled normally; when it is alone again,
# it floats again.
# The window list is kept from the event stream itself, and the windows are only
# checked when a window opens, closes, moves or (un)floats, not on every title change.
import errno, fcntl, json, os, signal, socket, subprocess, sys, time

APP_ID = "kitty"
WIDTH, HEIGHT = "78%", "82%"
TILED_WIDTH = "50%"  # same as default-column-width in layout.kdl
GONE_AFTER = 3  # refused connects in a row before a left-behind socket counts as a dead niri


def niri(*args):
    try:
        subprocess.run(["niri", "msg", "action", *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass  # niri binary gone: the event stream ends too and main() winds down


def key(w):
    """The fields that matter here; title changes etc. don't trigger an update."""
    return (w["app_id"], w["workspace_id"], w["is_floating"])


def update(wins, focused):
    by_ws = {}
    for w in wins.values():
        by_ws.setdefault(w["workspace_id"], []).append(w)
    for ws_wins in by_ws.values():
        tiled = False
        if len(ws_wins) == 1:
            w = ws_wins[0]
            if w["app_id"] == APP_ID and not w["is_floating"]:
                wid = str(w["id"])
                niri("move-window-to-floating", "--id", wid)
                niri("set-window-width", "--id", wid, WIDTH)
                niri("set-window-height", "--id", wid, HEIGHT)
                niri("center-window", "--id", wid)
        else:
            for w in ws_wins:
                if w["app_id"] == APP_ID and w["is_floating"]:
                    wid = str(w["id"])
                    niri("move-window-to-tiling", "--id", wid)
                    # Drop the floating size so it matches the other tiled windows
                    niri("set-window-width", "--id", wid, TILED_WIDTH)
                    niri("reset-window-height", "--id", wid)
                    tiled = True
            # niri keeps the view scrolled to where the floating window was, so the other
            # column hangs off the screen. Going to the first column and back scrolls it right.
            if tiled and any(w["id"] == focused for w in ws_wins):
                niri("focus-column-first")
                niri("focus-window", "--id", str(focused))


def single_instance(name):
    """Exit quietly if another instance holds the lock. The lock belongs to the open fd, so it
    is released when this process ends, also on a crash. The fd is never closed on purpose."""
    run_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    try:
        fd = os.open(os.path.join(run_dir, name), os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    except OSError:
        return  # no usable lock file: run unprotected rather than not at all
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)
    except OSError:
        return  # locking not supported here: run unprotected rather than not at all


def connect_error(sock):
    """errno of a connect to niri's socket, 0 if it connects. A crashed niri leaves the socket
    file behind, so only a connect tells whether it is still there."""
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC)
    s.settimeout(0.5)
    try:
        s.connect(sock)
    except OSError as e:
        s.close()
        return e.errno or -1  # e.g. a path too long for a socket has no errno
    try:
        # A real request, read back, so niri doesn't log a broken client
        s.sendall(b'"Version"\n')
        s.recv(4096)
    except OSError:
        pass
    finally:
        s.close()
    return 0


def main():
    sock = os.environ.get("NIRI_SOCKET", "")
    name = os.path.basename(sock)
    if not name:
        sys.exit(0)
    # One lock per niri instance, so a new session doesn't wait for the old one to exit
    single_instance(f"kitty-float-niri-{name}.lock")
    # Signals end us cleanly (exit 0, no traceback); run() takes the child along
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, lambda *_: sys.exit(0))
    run(sock)


def run(sock):
    refused = 0
    while True:
        wins = {}
        focused = None
        try:
            proc = subprocess.Popen(["niri", "msg", "--json", "event-stream"], stdout=subprocess.PIPE, text=True)
        except OSError:
            sys.exit(0)  # no niri binary: nothing to do
        try:
            stream(proc, wins, focused)
        except BaseException:
            # A signal (SystemExit) or a crash: don't leave the child behind
            proc.terminate()
            proc.wait()
            raise
        proc.wait()
        # Our niri is gone for good (a new one starts its own instance): its socket file is
        # removed, or left behind by a crash with nobody listening. Only a few refusals in a row
        # count, so a short hiccup doesn't end us.
        err = connect_error(sock)
        refused = refused + 1 if err == errno.ECONNREFUSED else 0
        if (err and not os.path.exists(sock)) or refused >= GONE_AFTER:
            sys.exit(0)
        time.sleep(1)  # the stream broke -> reconnect


def stream(proc, wins, focused):
    """Follow the event stream until it ends."""
    for line in proc.stdout:
        # Cheap prefix check, so other events aren't parsed at all
        if line.startswith('{"WindowFocusChanged'):
            focused = json.loads(line)["WindowFocusChanged"]["id"]
            continue
        if line.startswith('{"WindowsChanged'):
            wins = {w["id"]: w for w in json.loads(line)["WindowsChanged"]["windows"]}
            focused = next((w["id"] for w in wins.values() if w["is_focused"]), focused)
        elif line.startswith('{"WindowOpenedOrChanged'):
            w = json.loads(line)["WindowOpenedOrChanged"]["window"]
            old = wins.get(w["id"])
            wins[w["id"]] = w
            if w["is_focused"]:
                focused = w["id"]
            if old is not None and key(old) == key(w):
                continue
        elif line.startswith('{"WindowClosed'):
            if wins.pop(json.loads(line)["WindowClosed"]["id"], None) is None:
                continue
        else:
            continue
        update(wins, focused)


if __name__ == "__main__":
    main()

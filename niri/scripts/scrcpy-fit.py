#!/usr/bin/env python3
# Fits the scrcpy window (phone mirror) to the phone's picture, so it never shows black bars.
# Portrait: stays tiled, its column gets the width that matches the picture at the tile height.
# Landscape: floats, as large as the output allows in the picture's aspect ratio, centred.
# Turning back to portrait tiles it again (where niri puts the column) and fits its width.
# niri gets no event when the phone turns (scrcpy just letterboxes a tiled window), so while a
# scrcpy window is open, one adb shell per phone reports the display size: the phone checks it
# once a second and only sends changes, plus a keep-alive every 10 s, so the loop on the phone
# ends with the connection. Without a scrcpy window only the niri event stream is read.
# Each step is done once per orientation / size, so our own layout events don't loop.
import fcntl, json, os, re, selectors, signal, subprocess, sys, time

APP_ID = "scrcpy"
GAPS = 10  # same as gaps in layout.kdl
# Exclusive zone of the quickshell bar: Theme.barHeight (32), 32.8 logical px at scale 1.25
BAR_HEIGHT = 33
TIMEOUT = 5  # seconds for each niri msg / adb call
STALE = 25  # seconds without a line (keep-alive every 10 s) before adb counts as hung
SERIAL_RE = re.compile(r"[A-Za-z0-9._][A-Za-z0-9._:-]*")
SIZE_RE = re.compile(rb"cur=([0-9]{1,5})x([0-9]{1,5})")
# Runs on the phone. A constant: nothing from outside goes into it.
REMOTE = (
    "p=; n=0; while :; do "
    "c=$(dumpsys window displays 2>/dev/null"
    " | grep -A1 -E 'Display: mDisplayId=0( |$)' | grep -o 'cur=[0-9]*x[0-9]*'); "
    'n=$((n+1)); if [ "$c" != "$p" ] || [ $n -ge 10 ]; then echo "$c"; p=$c; n=0; fi; '
    "sleep 1; done"
)
DEVNULL = subprocess.DEVNULL
NIRI_SOCKET = os.environ.get("NIRI_SOCKET", "")


def num(v, lo=1, hi=100000):
    """A sane int from IPC data, so only plain numbers reach a command line."""
    if type(v) is not int or not lo <= v < hi:
        raise ValueError(v)
    return v


def read_pid_max():
    try:
        with open("/proc/sys/kernel/pid_max") as f:
            return int(f.read())
    except (OSError, ValueError):
        return 2 ** 22


PID_MAX = read_pid_max()


def backoff(fails):
    return min(30, 2 ** fails)


def niri(*args):
    try:
        subprocess.run(["niri", "msg", "action", *args], stdin=DEVNULL, stdout=DEVNULL,
                       stderr=DEVNULL, timeout=TIMEOUT)
    except (OSError, subprocess.SubprocessError):
        pass


def run_out(argv):
    """stdout of a command, or None if it fails or hangs."""
    try:
        r = subprocess.run(argv, stdin=DEVNULL, capture_output=True, text=True, timeout=TIMEOUT)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout if r.returncode == 0 else None


def valid_serial(s):
    s = (s or "").strip()
    return s if SERIAL_RE.fullmatch(s) else None


def resolve_serial(pid):
    """The adb serial this scrcpy process mirrors, from its command line (see mirror.sh)."""
    try:
        with open(f"/proc/{num(pid, 1, PID_MAX + 1)}/cmdline", "rb") as f:
            args = f.read().decode(errors="replace").split("\0")[1:]
    except (OSError, ValueError, TypeError):
        return None
    select = []
    for i, a in enumerate(args):
        if a == "--":  # end of options
            break
        if a in ("-s", "--serial"):
            return valid_serial(args[i + 1] if i + 1 < len(args) else None)
        if a.startswith("--serial="):
            return valid_serial(a[len("--serial="):])
        if a.startswith("-s") and not a.startswith("--"):
            return valid_serial(a[2:])
        if a.startswith("--tcpip="):
            addr = a[len("--tcpip="):].lstrip("+")
            if not addr:
                return None
            return valid_serial(addr if ":" in addr else addr + ":5555")
        if a in ("-d", "--select-usb"):
            select = ["-d"]
        elif a in ("-e", "--select-tcpip", "--tcpip"):
            select = ["-e"]
    return valid_serial(run_out(["adb", *select, "get-serialno"]))


def output_size(ws_id):
    """Logical size of the output showing the workspace."""
    wss = json.loads(run_out(["niri", "msg", "--json", "workspaces"]) or "null")
    outs = json.loads(run_out(["niri", "msg", "--json", "outputs"]) or "null")
    name = next((w.get("output") for w in wss if w.get("id") == ws_id), None)
    out = outs.get(name) or next(iter(outs.values()))
    return num(out["logical"]["width"]), num(out["logical"]["height"])


class Win:
    def __init__(self, w):
        self.w = w
        self.serial = None
        self.fails = 0
        self.retry = 0.0
        self.orient = None  # landscape (True/False) last acted on
        self.fit = None  # (picture w, h, window h) the column width was last set for


class Watcher:
    def __init__(self):
        self.proc = None
        self.buf = b""
        self.fails = 0
        self.next_start = 0.0
        self.last = 0.0  # when the last line came in


class Fitter:
    def __init__(self):
        self.sel = selectors.DefaultSelector()
        self.windows = {}  # window id -> Win
        self.watchers = {}  # serial -> Watcher
        self.sizes = {}  # serial -> (w, h) of the phone display as it is turned now

    # adb watchers

    def start(self, serial, wt):
        try:
            wt.proc = subprocess.Popen(["adb", "-s", serial, "shell", REMOTE], stdin=DEVNULL,
                                       stdout=subprocess.PIPE, stderr=DEVNULL)
        except OSError:
            wt.fails += 1
            wt.next_start = time.monotonic() + backoff(wt.fails)
            return
        wt.buf = b""
        wt.last = time.monotonic()
        self.sel.register(wt.proc.stdout, selectors.EVENT_READ, serial)

    def retry_later(self, wt):
        self.halt(wt)
        wt.fails += 1
        wt.next_start = time.monotonic() + backoff(wt.fails)

    def halt(self, wt):
        if wt.proc is None:
            return
        self.sel.unregister(wt.proc.stdout)
        wt.proc.terminate()
        try:
            wt.proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            wt.proc.kill()
            wt.proc.wait()
        wt.proc.stdout.close()
        wt.proc = None

    def on_adb(self, serial, data):
        wt = self.watchers[serial]
        if not data:  # adb ended (phone gone, adb restarted): try again later
            self.retry_later(wt)
            return
        wt.buf += data
        *lines, wt.buf = wt.buf.split(b"\n")
        if len(wt.buf) > 4096:
            wt.buf = b""
        if lines:
            wt.last = time.monotonic()
        for line in lines:
            m = SIZE_RE.fullmatch(line.strip())
            try:
                size = (num(int(m[1])), num(int(m[2]))) if m else None
            except ValueError:
                size = None
            if size is None:
                continue
            wt.fails = 0
            if self.sizes.get(serial) != size:
                self.sizes[serial] = size
                for st in list(self.windows.values()):
                    if st.serial == serial:
                        self.reconcile(st)

    def sync(self):
        """Resolve serials and run exactly one watcher per phone that has a scrcpy window."""
        now = time.monotonic()
        for st in self.windows.values():
            if st.serial is None and now >= st.retry:
                st.serial = resolve_serial(st.w.get("pid"))
                if st.serial is None:
                    st.fails += 1
                    st.retry = time.monotonic() + backoff(st.fails)
        needed = {st.serial for st in self.windows.values() if st.serial}
        for serial in list(self.watchers):
            if serial not in needed:
                self.halt(self.watchers.pop(serial))
                self.sizes.pop(serial, None)
        for serial in needed:
            wt = self.watchers.setdefault(serial, Watcher())
            if wt.proc is not None and now - wt.last > STALE:
                self.retry_later(wt)  # hung (e.g. Wi-Fi gone): no keep-alive came in
            elif wt.proc is None and now >= wt.next_start:
                self.start(serial, wt)
        for st in list(self.windows.values()):
            self.reconcile(st)

    def next_timeout(self):
        times = [st.retry for st in self.windows.values() if st.serial is None]
        times += [wt.next_start if wt.proc is None else wt.last + STALE
                  for wt in self.watchers.values()]
        return max(0.0, min(times) - time.monotonic()) if times else None

    def reset(self):
        for wt in self.watchers.values():
            self.halt(wt)
        self.watchers.clear()
        self.windows.clear()
        self.sizes.clear()

    # layout

    def reconcile(self, st):
        try:
            self.fit_window(st)
        except (KeyError, TypeError, ValueError, IndexError, AttributeError, StopIteration):
            pass  # incomplete data (window just opened, output gone): next event retries

    def fit_window(self, st):
        size = self.sizes.get(st.serial)
        if size is None:
            return
        vw, vh = size
        w = st.w
        wid = str(num(w["id"], 0, 2 ** 64))  # niri window ids are u64 and only count up
        layout = w["layout"]
        floating = bool(w["is_floating"])
        landscape = vw > vh
        if landscape != st.orient:
            if landscape:
                ow, oh = output_size(w["workspace_id"])
                width = ow - 2 * GAPS
                height = round(width * vh / vw)
                if height > oh - BAR_HEIGHT - 2 * GAPS:
                    height = oh - BAR_HEIGHT - 2 * GAPS
                    width = round(height * vw / vh)
                width, height = num(width), num(height)
                st.orient, st.fit = landscape, None
                if not floating:
                    niri("move-window-to-floating", "--id", wid)
                niri("set-window-width", "--id", wid, str(width))
                niri("set-window-height", "--id", wid, str(height))
                niri("center-window", "--id", wid)
                return
            st.orient, st.fit = landscape, None
            if floating:
                niri("move-window-to-tiling", "--id", wid)
                return  # fitted once the tiled layout comes in
        if landscape or floating:
            return
        win_w, win_h = num(layout["window_size"][0]), num(layout["window_size"][1])
        key = (vw, vh, win_h)
        if key == st.fit:
            return
        st.fit = key
        want = num(round(win_h * vw / vh))
        if abs(win_w - want) > 1:
            niri("set-window-width", "--id", wid, str(want))

    # niri events

    def on_event(self, line):
        try:
            if line.startswith(b'{"WindowLayoutsChanged'):
                if not self.windows:
                    return
                for wid, layout in json.loads(line)["WindowLayoutsChanged"]["changes"]:
                    st = self.windows.get(wid)
                    if st is not None:
                        st.w["layout"] = layout
                        self.reconcile(st)
            elif line.startswith(b'{"WindowsChanged'):
                wins = json.loads(line)["WindowsChanged"]["windows"]
                new = {w["id"]: w for w in wins if w["app_id"] == APP_ID}
                for wid in list(self.windows):
                    if wid not in new:
                        del self.windows[wid]
                for wid, w in new.items():
                    if wid in self.windows:
                        self.windows[wid].w = w
                    else:
                        self.windows[wid] = Win(w)
                self.sync()
            elif line.startswith(b'{"WindowOpenedOrChanged'):
                # Title changes of other windows aren't even parsed
                if not self.windows and b'"app_id":"' + APP_ID.encode() + b'"' not in line:
                    return
                w = json.loads(line)["WindowOpenedOrChanged"]["window"]
                st = self.windows.get(w["id"])
                if w["app_id"] == APP_ID:
                    if st is None:
                        self.windows[w["id"]] = Win(w)
                        self.sync()
                    else:
                        st.w = w
                        self.reconcile(st)
                elif st is not None:
                    del self.windows[w["id"]]
                    self.sync()
            elif line.startswith(b'{"WindowClosed'):
                if self.windows.pop(json.loads(line)["WindowClosed"]["id"], None) is not None:
                    self.sync()
        except (KeyError, TypeError, ValueError):
            pass

    def stream(self):
        """Read the niri event stream until it ends."""
        try:
            proc = subprocess.Popen(["niri", "msg", "--json", "event-stream"], stdin=DEVNULL,
                                    stdout=subprocess.PIPE, stderr=DEVNULL)
        except OSError:
            return
        self.sel.register(proc.stdout, selectors.EVENT_READ, None)
        buf = b""
        try:
            while True:
                for key, _ in self.sel.select(self.next_timeout()):
                    if key.fileobj.closed:  # watcher stopped while handling an earlier event
                        continue
                    data = os.read(key.fileobj.fileno(), 65536)
                    if key.data is not None:
                        self.on_adb(key.data, data)
                        continue
                    if not data:
                        return
                    buf += data
                    *lines, buf = buf.split(b"\n")
                    for line in lines:
                        self.on_event(line)
                t = self.next_timeout()
                if t is not None and t <= 0:
                    self.sync()
        finally:
            self.sel.unregister(proc.stdout)
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
            proc.stdout.close()
            self.reset()


def single_instance():
    """Exit if another instance runs for this niri. The lock goes away with the process."""
    run_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    # One lock per niri socket, so a new niri session isn't blocked by an old instance
    sock = re.sub(r"[^A-Za-z0-9._-]", "_", os.path.basename(NIRI_SOCKET)) or "default"
    fd = os.open(os.path.join(run_dir, f"scrcpy-fit.{sock}.lock"),
                 os.O_RDWR | os.O_CREAT | os.O_CLOEXEC | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        sys.exit(0)
    return fd


def main():
    lock = single_instance()  # noqa: F841 (held open until exit)
    # Stop cleanly on SIGTERM, so no adb shell is left behind
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    fitter = Fitter()
    delay = 1
    while True:
        started = time.monotonic()
        fitter.stream()
        # Our niri is gone for good (a new one has its own socket and starts its own instance)
        if NIRI_SOCKET and not os.path.exists(NIRI_SOCKET):
            sys.exit(0)
        # The stream broke: reconnect, waiting longer while it keeps failing
        delay = 1 if time.monotonic() - started > 30 else min(30, delay * 2)
        time.sleep(delay)


if __name__ == "__main__":
    main()

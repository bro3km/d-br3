#!/usr/bin/env python3
# Move the focused window to the screen on the left or right (binds.kdl, Mod+Shift+Alt+Left/Right).
# Not while duplicating (display-menu.py): the second screen is then moved far to the right and
# covered by the wl-mirror window, so a window moved there would be out of sight. Then nothing
# moves in either direction and a notification says why.
# Duplicating is detected by the mirror window itself, not by the state files of display-menu.py.
# If niri does not answer or answers garbage, nothing moves.
import json, subprocess, sys

MIRROR_APP_ID = "at.yrlf.wl_mirror"  # same as display-menu.py
TIMEOUT = 2  # seconds for niri msg and notify-send; a key press should not hang around
ACTIONS = {"left": "move-window-to-monitor-left", "right": "move-window-to-monitor-right"}


def run(cmd, **kwargs):
    """subprocess.run with a timeout; None if the command hangs or can't be started."""
    try:
        return subprocess.run(cmd, timeout=TIMEOUT, **kwargs)
    except (OSError, subprocess.SubprocessError):
        return None


def notify(text):
    run(["notify-send", "-a", "Bildschirm", "Screen", text])


def mirror_open():
    """True if a wl-mirror window is open, False if not, None if niri can't tell."""
    r = run(["niri", "msg", "--json", "windows"], capture_output=True, text=True)
    if r is None or r.returncode != 0:
        return None
    try:
        windows = json.loads(r.stdout)
    except ValueError:
        return None
    if not isinstance(windows, list) or not all(isinstance(w, dict) for w in windows):
        return None
    return any(w.get("app_id") == MIRROR_APP_ID for w in windows)


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ACTIONS:
        print("usage: move-to-screen.py left|right", file=sys.stderr)
        return 2
    mirror = mirror_open()
    if mirror is None:
        notify("niri is not responding.")
        return 1
    if mirror:
        notify("Not available while duplicating.")
        return 0
    run(["niri", "msg", "action", ACTIONS[sys.argv[1]]], stdout=subprocess.DEVNULL)
    return 0


if __name__ == "__main__":
    sys.exit(main())

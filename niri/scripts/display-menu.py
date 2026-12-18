#!/usr/bin/env python3
# Display menu like Win+P on Windows: laptop only, duplicate, extend, second screen only.
# niri can't mirror outputs itself, so "Duplicate" uses wl-mirror.
# The changes are temporary (niri msg output).
# When duplicating, the second screen switches to the laptop's resolution if its panel has
# the same aspect ratio (like Windows), and gets its previous mode back when leaving duplicate.
# Otherwise the mirror is scaled to fit, with black bars (wl-mirror --scaling fit).
import json, os, shutil, subprocess, sys

LAPTOP_ONLY = "Nur PC-Bildschirm"
DUPLICATE = "Duplizieren"
EXTEND = "Erweitern"
EXTERNAL_ONLY = "Nur zweiter Bildschirm"

RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
# Output and mode of the second screen before duplicating, so it can be restored afterwards.
SAVED_MODE = os.path.join(RUNTIME_DIR, "display-menu-mode.json")
# Names of the screens that duplicate moved apart ({"internal": ..., "external": ...}).
SEPARATED = os.path.join(RUNTIME_DIR, "display-menu-separated.json")
# While duplicating, the second screen is moved this far away in the layout. niri only lets
# the pointer cross between screens that touch, so it can't slip onto the mirror anymore.
FAR_AWAY = 10000
# Workspace that was active on the second screen before duplicating ({"output": ..., "id": ...}).
SAVED_WORKSPACE = os.path.join(RUNTIME_DIR, "display-menu-workspace.json")
MIRROR_APP_ID = "at.yrlf.wl_mirror"
TIMEOUT = 5  # seconds for niri msg, notify-send and pkill
# fuzzel waits for the user, so it gets much longer. Without any limit a fuzzel that never
# shows up (e.g. while the screen is locked) would keep this script around forever.
# After this the menu closes like Escape.
PICK_TIMEOUT = 120


def run(cmd, timeout=TIMEOUT, **kwargs):
    """subprocess.run with a timeout; None if the command hangs or can't be started."""
    try:
        return subprocess.run(cmd, timeout=timeout, **kwargs)
    except (OSError, subprocess.SubprocessError):
        return None


def notify(text):
    run(["notify-send", "-a", "Bildschirm", "Bildschirm", text])


def output(name, *args):
    run(["niri", "msg", "output", name, *args], stdout=subprocess.DEVNULL)


def get_outputs():
    r = run(["niri", "msg", "--json", "outputs"], capture_output=True, text=True)
    if r is None:
        # Without the outputs every later step would guess; stop before changing anything else
        notify("niri is not responding.")
        sys.exit(1)
    return json.loads(r.stdout or "{}")


def stop_mirror():
    run(["pkill", "-x", "wl-mirror"])


def mode_string(mode):
    return f"{mode['width']}x{mode['height']}@{mode['refresh_rate'] / 1000:.3f}"


def preferred_mode(out):
    modes = out.get("modes") or []
    return next((m for m in modes if m["is_preferred"]), modes[0] if modes else None)


def current_mode(out):
    """The active mode, or the preferred one if the output is off."""
    modes = out.get("modes") or []
    idx = out.get("current_mode")
    if idx is not None and idx < len(modes):
        return modes[idx]
    return preferred_mode(out)


def same_ratio(a, b):
    return a["width"] * b["height"] == a["height"] * b["width"]


def matching_mode(target, out):
    """Mode of `out` with the target's size, else the largest with its aspect ratio that is
    not bigger. None if the panel's own aspect ratio differs (that would distort or blur)."""
    native = preferred_mode(out)
    if not native or not same_ratio(native, target):
        return None
    modes = [m for m in out["modes"] if same_ratio(m, target)
             and m["width"] <= target["width"]]
    if not modes:
        return None
    return max(modes, key=lambda m: (m["width"], m["refresh_rate"]))


def read_saved(path=None):
    try:
        with open(path or SAVED_MODE) as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def clear_saved(path=None):
    try:
        os.remove(path or SAVED_MODE)
    except OSError:
        pass


def separate_screens(internal, external):
    """Move the second screen away from the laptop so the pointer stays on the laptop."""
    laptop = get_outputs()[internal].get("logical")
    if not laptop:
        return
    with open(SEPARATED, "w") as f:
        json.dump({"internal": internal, "external": external}, f)
    # Pin the laptop explicitly, otherwise niri moves it right next to the second screen again.
    output(internal, "position", "set", str(laptop["x"]), str(laptop["y"]))
    output(external, "position", "set",
           str(laptop["x"] + laptop["width"] + FAR_AWAY), str(laptop["y"]))


def is_separated(internal, external):
    """Also catches a separation whose state file got lost."""
    outputs = get_outputs()
    a = outputs.get(internal, {}).get("logical")
    b = outputs.get(external, {}).get("logical")
    return bool(a and b and b["x"] >= a["x"] + a["width"] + FAR_AWAY)


def restore_positions(internal, external):
    """Back to niri's automatic placement. Restoring the old coordinates would pin them,
    which leaves a gap if the second screen gets narrower later (other monitor or scale).
    niri also applies this to an unplugged screen once it is plugged in again."""
    saved = read_saved(SEPARATED)
    clear_saved(SEPARATED)
    if saved:
        names = [saved.get("external"), saved.get("internal")]
    elif internal and external and is_separated(internal, external):
        names = [external, internal]
    else:
        return
    for name in names:
        if isinstance(name, str) and name:
            output(name, "position", "auto")


def match_resolution(internal, external):
    outputs = get_outputs()
    target = current_mode(outputs[internal])
    ext = outputs[external]
    ext_current = current_mode(ext)
    if not target or not ext_current:
        return
    if (ext_current["width"], ext_current["height"]) == (target["width"], target["height"]):
        return  # already the right size, don't switch just for the refresh rate
    mode = matching_mode(target, ext)
    if not mode:
        return
    saved = read_saved()
    # Keep a file from an earlier duplicate of this screen: it holds the mode from before.
    if not saved or saved.get("output") != external:
        previous = "auto" if ext_current == preferred_mode(ext) else mode_string(ext_current)
        with open(SAVED_MODE, "w") as f:
            json.dump({"output": external, "mode": previous}, f)
    output(external, "mode", mode_string(mode))


def restore_resolution(external):
    saved = read_saved()
    clear_saved()
    if not saved or saved.get("output") != external:
        return
    mode = saved.get("mode", "auto")
    # niri accepts unknown modes without an error, so check it still exists.
    modes = get_outputs().get(external, {}).get("modes") or []
    if mode != "auto" and mode not in map(mode_string, modes):
        mode = "auto"
    output(external, "mode", mode)


def niri_list(what):
    """`niri msg --json <what>` as a list; None if niri hangs, fails or returns garbage."""
    r = run(["niri", "msg", "--json", what], capture_output=True, text=True)
    if r is None or r.returncode != 0:
        return None
    try:
        data = json.loads(r.stdout)
    except ValueError:
        return None
    return data if isinstance(data, list) and all(isinstance(i, dict) for i in data) else None


def show_workspace(internal, external, ws_id):
    """Activate workspace `ws_id` on the second screen, then focus the laptop again.
    wl-mirror opens on the active workspace of the second screen. The index is resolved right
    before switching: it is relative to the focused monitor and changes, the id doesn't."""
    run(["niri", "msg", "action", "focus-monitor", external], stdout=subprocess.DEVNULL)
    try:
        workspaces = niri_list("workspaces") or []
        ws = next((w for w in workspaces
                   if w.get("id") == ws_id and w.get("output") == external), None)
        if ws and isinstance(ws.get("idx"), int):
            run(["niri", "msg", "action", "focus-workspace", str(ws["idx"])],
                stdout=subprocess.DEVNULL)
    finally:
        run(["niri", "msg", "action", "focus-monitor", internal], stdout=subprocess.DEVNULL)


def prepare_mirror_workspace(internal, external):
    """Make an empty workspace active on the second screen, so the mirror gets it alone.
    Otherwise it only becomes one more column next to the windows already there and, with
    open-focused false, stays out of view. Remembers the previous workspace for leaving."""
    workspaces = niri_list("workspaces")
    windows = niri_list("windows")
    if workspaces is None or windows is None:
        return
    # The old mirror may still be closing, so it doesn't count as occupying a workspace.
    busy = {w.get("workspace_id") for w in windows if w.get("app_id") != MIRROR_APP_ID}
    on_ext = [w for w in workspaces if w.get("output") == external]
    active = next((w for w in on_ext if w.get("is_active")), None)
    if not active:
        return
    if active["id"] not in busy and active.get("name") is None:
        return  # already an empty one, e.g. duplicating twice in a row
    empty = [w for w in on_ext if w.get("name") is None and w.get("id") not in busy
             and isinstance(w.get("idx"), int)]
    if not empty:
        return
    target = max(empty, key=lambda w: w["idx"])  # niri keeps an empty one at the end
    saved = read_saved(SAVED_WORKSPACE)
    # Keep the workspace from an earlier duplicate as long as it still exists there.
    keep = bool(saved and saved.get("output") == external
                and any(w.get("id") == saved.get("id") for w in on_ext))
    if not keep:
        try:
            with open(SAVED_WORKSPACE, "w") as f:
                json.dump({"output": external, "id": active["id"]}, f)
        except OSError:
            return
    show_workspace(internal, external, target["id"])


def restore_workspace(internal, external):
    saved = read_saved(SAVED_WORKSPACE)
    clear_saved(SAVED_WORKSPACE)
    ws_id = saved.get("id") if saved else None
    if not saved or saved.get("output") != external or not isinstance(ws_id, int):
        return
    workspaces = niri_list("workspaces")
    if workspaces is None:
        return
    ws = next((w for w in workspaces
               if w.get("id") == ws_id and w.get("output") == external), None)
    if ws and not ws.get("is_active"):
        show_workspace(internal, external, ws_id)


def leave_duplicate(internal, external):
    stop_mirror()
    restore_workspace(internal, external)
    restore_resolution(external)
    restore_positions(internal, external)


def main():
    outputs = get_outputs()
    internal = next((n for n in outputs if n.startswith("eDP")), None)
    external = next((n for n in outputs if n != internal), None)
    if not internal or not external:
        # The second screen was unplugged: clean up a mirror and saved state left behind.
        stop_mirror()
        saved = read_saved()
        if saved and saved.get("output"):
            restore_resolution(saved["output"])  # niri applies it once it is plugged in again
        clear_saved()
        clear_saved(SAVED_WORKSPACE)
        restore_positions(internal, external)
        notify("Kein zweiter Bildschirm angeschlossen.")
        return

    picked = run(
        ["fuzzel", "--dmenu", "--prompt", "Bildschirm: ", "--lines", "4", "--minimal-lines"],
        timeout=PICK_TIMEOUT, input="\n".join([LAPTOP_ONLY, DUPLICATE, EXTEND, EXTERNAL_ONLY]),
        capture_output=True, text=True,
    )
    choice = picked.stdout.strip() if picked else ""

    # Always turn the target on before turning the other one off, so there is never no output.
    if choice == LAPTOP_ONLY:
        leave_duplicate(internal, external)
        output(internal, "on")
        output(external, "off")
    elif choice == EXTEND:
        leave_duplicate(internal, external)
        output(internal, "on")
        output(external, "on")
    elif choice == EXTERNAL_ONLY:
        leave_duplicate(internal, external)
        output(external, "on")
        output(internal, "off")
    elif choice == DUPLICATE:
        if not shutil.which("wl-mirror"):
            notify("Für Duplizieren wird wl-mirror gebraucht: sudo pacman -S wl-mirror")
            return
        output(internal, "on")
        output(external, "on")
        # Coming from "second screen only", the second screen still has focus, and the
        # mirror window would take it there despite open-focused false.
        run(["niri", "msg", "action", "focus-monitor", internal], stdout=subprocess.DEVNULL)
        match_resolution(internal, external)
        separate_screens(internal, external)
        stop_mirror()
        prepare_mirror_workspace(internal, external)
        # fit: the whole laptop image is shown; if the aspect ratios differ (16:10 laptop on
        # a 16:9 screen), there are black bars at the sides. cover would fill the screen
        # but cut off the top bar and the bottom edge.
        subprocess.Popen(["wl-mirror", "--scaling", "fit", "--fullscreen-output", external, internal],
                         start_new_session=True)


if __name__ == "__main__":
    main()

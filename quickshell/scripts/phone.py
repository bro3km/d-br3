#!/usr/bin/env python3
# KDE Connect state of the paired phone for Phone.qml: prints the whole state as one JSON
# line at start and after every change, driven by kdeconnectd's D-Bus signals (no polling).
# Reads never start the daemon (NO_AUTO_START), so "Quit (disconnect)" in the panel sticks.
# Exits when stdin is closed (quickshell quit or reloaded), so no stream is left behind.
# Usage: phone.py
import json
import os
import re
import sys
import time

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gio, GLib, GLibUnix  # noqa: E402

SERVICE = "org.kde.kdeconnect"
BASE = "/modules/kdeconnect"
IFACE = "org.kde.kdeconnect"
# Device and notification ids become D-Bus object paths
SAFE_ID = re.compile(r"^[A-Za-z0-9_]+$")
IPV4 = re.compile(r"^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$")
# Interfaces whose signals change the shown state (mpris, sms, ... are ignored)
WATCHED = {
    IFACE + ".daemon",
    IFACE + ".device",
    IFACE + ".device.battery",
    IFACE + ".device.notifications",
    IFACE + ".device.notifications.notification",
}
# Signals often come in bursts (a notification posts and updates), one refresh per burst
DEBOUNCE_MS = 200

bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
owner = None  # unique bus name of kdeconnectd, None while it isn't running
subscription = 0
pending = 0
last = None
# KDE Connect has no timestamp: time a notification was first seen (ms since the epoch)
first_seen = {}


def call(path, iface, method, args=None):
    return bus.call_sync(SERVICE, path, iface, method, args, None,
                         Gio.DBusCallFlags.NO_AUTO_START, 2000, None).unpack()


def props(path, iface):
    return call(path, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", (iface,)))[0]


def notification(path, nid):
    p = props(f"{path}/{nid}", IFACE + ".device.notifications.notification")
    title, text = str(p.get("title", "")), str(p.get("text", ""))
    if not title and not text:
        text = str(p.get("ticker", ""))
    return {
        "id": nid,
        "app": str(p.get("appName", "")),
        "title": title,
        "text": text,
        "dismissable": bool(p.get("dismissable", False)),
        "replyId": str(p.get("replyId", "")),
        "time": first_seen.setdefault(nid, int(time.time() * 1000)),
    }


def state():
    s = {"daemon": owner is not None, "id": "", "name": "", "reachable": False, "ip": "",
         "charge": -1, "charging": False, "notifications": []}
    if owner is None:
        return s
    try:
        # Paired devices, the first reachable one is shown
        ids = [i for i in call(BASE, IFACE + ".daemon", "devices", GLib.Variant("(bb)", (False, True)))[0]
               if SAFE_ID.match(i)]
        if not ids:
            return s
        devices = [(i, props(f"{BASE}/devices/{i}", IFACE + ".device")) for i in ids]
        dev_id, dev = next((d for d in devices if d[1].get("isReachable")), devices[0])
    except GLib.Error as e:
        print("phone.py:", e.message, file=sys.stderr)
        return s
    path = f"{BASE}/devices/{dev_id}"
    s.update(id=dev_id, name=str(dev.get("name", "")), reachable=bool(dev.get("isReachable", False)),
             ip=next((a for a in dev.get("reachableAddresses", []) if IPV4.match(a)), ""))
    if not s["reachable"]:
        return s
    # Plugins may be disabled or not loaded yet: each part on its own
    try:
        bat = props(path + "/battery", IFACE + ".device.battery")
        s.update(charge=int(bat.get("charge", -1)), charging=bool(bat.get("isCharging", False)))
    except GLib.Error:
        pass
    try:
        nids = [n for n in call(path + "/notifications", IFACE + ".device.notifications", "activeNotifications")[0]
                if SAFE_ID.match(n)]
    except GLib.Error:
        nids = []
    for nid in nids:
        try:
            s["notifications"].append(notification(path + "/notifications", nid))
        except GLib.Error:
            pass
    s["notifications"].sort(key=lambda n: n["time"], reverse=True)
    for nid in set(first_seen) - set(nids):
        del first_seen[nid]
    return s


def flush():
    global pending, last
    pending = 0
    line = json.dumps(state(), ensure_ascii=False)
    if line != last:
        last = line
        print(line, flush=True)
    return GLib.SOURCE_REMOVE


def schedule():
    global pending
    if not pending:
        pending = GLib.timeout_add(DEBOUNCE_MS, flush)


def on_signal(conn, sender, path, iface, member, params):
    if iface in WATCHED:
        schedule()


def appeared(conn, name, name_owner):
    global owner, subscription
    if subscription:
        bus.signal_unsubscribe(subscription)
    owner = name_owner
    # Only signals of the current kdeconnectd connection, a restarted daemon gets a new one
    subscription = bus.signal_subscribe(name_owner, None, None, None, None, Gio.DBusSignalFlags.NONE, on_signal)
    schedule()


def vanished(conn, name):
    global owner, subscription
    owner = None
    if subscription:
        bus.signal_unsubscribe(subscription)
        subscription = 0
    schedule()


def stdin_event(fd, condition):
    # quickshell never writes: end of file (or an error) means it is gone
    try:
        if os.read(fd, 4096):
            return GLib.SOURCE_CONTINUE
    except OSError:
        pass
    loop.quit()
    return GLib.SOURCE_REMOVE


def main():
    GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, sys.stdin.fileno(),
                         GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR, stdin_event)
    Gio.bus_watch_name_on_connection(bus, SERVICE, Gio.BusNameWatcherFlags.NONE, appeared, vanished)
    try:
        loop.run()
    except (BrokenPipeError, KeyboardInterrupt):
        pass


if __name__ == "__main__":
    main()

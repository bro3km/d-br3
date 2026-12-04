#!/usr/bin/env python3
# Bluetooth pairing agent (org.bluez.Agent1), so devices that want a code confirmed can be
# paired, also from the quick settings. Asks with a desktop notification: only its "Pair"
# action approves, everything else (Reject, closing, timeout, no notification server, errors)
# answers Rejected. Code entry (PIN/passkey) is rejected with a hint to use bluetoothctl.
# Registers again when bluetoothd restarts. One instance (lock in $XDG_RUNTIME_DIR), no polling.
# Usage: bt-agent.py
import fcntl
import os
import re
import signal
import sys
import unicodedata

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gio, GLib, GLibUnix  # noqa: E402

BLUEZ = "org.bluez"
AGENT_PATH = "/org/dbr3/BtAgent"
CAPABILITY = "DisplayYesNo"
REJECTED = "org.bluez.Error.Rejected"
NOTIF = "org.freedesktop.Notifications"
NOTIF_PATH = "/org/freedesktop/Notifications"
# Unanswered questions are rejected before BlueZ gives up on the agent
TIMEOUT_S = 30
APPROVE = "pair"
ASKING = ("RequestConfirmation", "RequestAuthorization", "AuthorizeService")
DEVICE_PATH = re.compile(r"/dev_([0-9A-F]{2}(?:_[0-9A-F]{2}){5})$")
# Quote lookalikes outside the Unicode categories Pi/Pf, which are removed as a whole
QUOTES = "\"'`„“”‚‘’«»‹›‛‟″′❛❜❝❞〝〞〟＂＇"

AGENT_XML = """<node><interface name="org.bluez.Agent1">
<method name="Release"/>
<method name="RequestPinCode"><arg type="o"/><arg type="s" direction="out"/></method>
<method name="DisplayPinCode"><arg type="o"/><arg type="s"/></method>
<method name="RequestPasskey"><arg type="o"/><arg type="u" direction="out"/></method>
<method name="DisplayPasskey"><arg type="o"/><arg type="u"/><arg type="q"/></method>
<method name="RequestConfirmation"><arg type="o"/><arg type="u"/></method>
<method name="RequestAuthorization"><arg type="o"/></method>
<method name="AuthorizeService"><arg type="o"/><arg type="s"/></method>
<method name="Cancel"/>
</interface></node>"""

system = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
bluez_owner = None  # unique name of bluetoothd, None while it isn't running
notif_owner = None  # unique name of the notification server (quickshell)
notif_subscription = 0
pending = set()  # open questions
by_id = {}  # notification id -> open question
display_id = 0  # last DisplayPasskey/DisplayPinCode notification, replaced by the next one


def clean(text):
    # Device names come from the remote device: printable only, no markup, short
    return "".join(c for c in text if c.isprintable() and c not in "<>&").strip()[:64]


def quoted(name):
    # Device name in quotes it can't break out of, so it can't pose as part of the text around it
    return "“" + "".join(c for c in name if c not in QUOTES and unicodedata.category(c) not in ("Pi", "Pf")) + "”"


def device(path):
    """Alias (else MAC) and MAC of a device object path."""
    m = DEVICE_PATH.search(path)
    mac = m.group(1).replace("_", ":") if m else clean(path)
    try:
        alias = system.call_sync(bluez_owner, path, "org.freedesktop.DBus.Properties", "Get",
                                 GLib.Variant("(ss)", ("org.bluez.Device1", "Alias")), GLib.VariantType("(v)"),
                                 Gio.DBusCallFlags.NO_AUTO_START, 2000, None).unpack()[0]
    except (GLib.Error, TypeError):
        alias = ""
    return clean(str(alias)) or mac, mac


def close_notification(owner, nid):
    session.call(owner, NOTIF_PATH, NOTIF, "CloseNotification", GLib.Variant("(u)", (nid,)), None,
                 Gio.DBusCallFlags.NO_AUTO_START, 2000, None, None, None)


class Question:
    """One BlueZ request waiting for the answer in its notification."""

    def __init__(self, invocation):
        self.invocation = invocation
        self.owner = notif_owner
        self.nid = 0
        self.timer = GLib.timeout_add_seconds(TIMEOUT_S, self.expired)
        pending.add(self)

    def expired(self):
        self.timer = 0
        self.finish(False)
        return GLib.SOURCE_REMOVE

    def finish(self, approve):
        # Answers exactly once, everything but an explicit approval is a rejection
        if self not in pending:
            return
        pending.discard(self)
        if self.timer:
            GLib.source_remove(self.timer)
            self.timer = 0
        if self.nid:
            by_id.pop(self.nid, None)
            close_notification(self.owner, self.nid)
        if approve:
            self.invocation.return_value(None)
        else:
            self.invocation.return_dbus_error(REJECTED, "Rejected")


def reject_all():
    for q in list(pending):
        q.finish(False)


def notified(conn, result, q):
    try:
        nid = conn.call_finish(result).unpack()[0]
    except GLib.Error as e:
        print("bt-agent.py: notification failed:", e.message, file=sys.stderr)
        q.finish(False)
        return
    if q not in pending:
        # Cancelled or timed out before the notification was shown
        close_notification(q.owner, nid)
        return
    q.nid = nid
    by_id[nid] = q


def ask(invocation, summary, body):
    if notif_owner is None:
        invocation.return_dbus_error(REJECTED, "No notification server")
        return
    q = Question(invocation)
    try:
        session.call(q.owner, NOTIF_PATH, NOTIF, "Notify",
                     GLib.Variant("(susssasa{sv}i)", ("Bluetooth", 0, "bluetooth", summary, body,
                                                      [APPROVE, "Pair", "reject", "Reject"],
                                                      {"urgency": GLib.Variant("y", 2)}, 0)),
                     GLib.VariantType("(u)"), Gio.DBusCallFlags.NO_AUTO_START, 5000, None, notified, q)
    except Exception as e:
        print("bt-agent.py: notification failed:", e, file=sys.stderr)
        q.finish(False)


def shown(conn, result, replace):
    global display_id
    try:
        nid = conn.call_finish(result).unpack()[0]
    except GLib.Error as e:
        print("bt-agent.py: notification failed:", e.message, file=sys.stderr)
        return
    if replace:
        display_id = nid


def inform(summary, body, replace=False):
    # Plain notification without actions, nothing depends on it
    if notif_owner is None:
        return
    session.call(notif_owner, NOTIF_PATH, NOTIF, "Notify",
                 GLib.Variant("(susssasa{sv}i)", ("Bluetooth", display_id if replace else 0, "bluetooth",
                                                  summary, body, [], {}, -1)),
                 GLib.VariantType("(u)"), Gio.DBusCallFlags.NO_AUTO_START, 5000, None, shown, replace)


def handle(method, args, invocation):
    # Methods that need no question are answered first, so a later error can't leave them open
    if method in ("Release", "Cancel"):
        invocation.return_value(None)
        reject_all()
    elif method == "RequestConfirmation":
        name, _ = device(args[0])
        ask(invocation, "Bluetooth pairing",
            f"Code: {args[1]:06d}\nDevice: {quoted(name)}\nOnly pair if the device shows the same code.")
    elif method == "RequestAuthorization":
        name, _ = device(args[0])
        ask(invocation, "Bluetooth pairing", f"Device {quoted(name)} wants to pair (without code).")
    elif method == "AuthorizeService":
        name, _ = device(args[0])
        ask(invocation, "Bluetooth service", f"Device {quoted(name)} wants to use a service.\nUUID: {clean(args[1])}")
    elif method in ("RequestPinCode", "RequestPasskey"):
        invocation.return_dbus_error(REJECTED, "Code entry not supported")
        name, mac = device(args[0])
        inform("Bluetooth pairing rejected",
               f"Device {quoted(name)} requires code entry. Pair in a terminal: bluetoothctl pair {mac}")
    elif method == "DisplayPasskey":
        invocation.return_value(None)
        name, _ = device(args[0])
        inform("Bluetooth pairing", f"Code: {args[1]:06d}\nEnter on device {quoted(name)}.", replace=True)
    elif method == "DisplayPinCode":
        invocation.return_value(None)
        name, _ = device(args[0])
        inform("Bluetooth pairing", f"Code: {clean(args[1])}\nEnter on device {quoted(name)}.", replace=True)
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def method_call(conn, sender, path, iface, method, params, invocation):
    # Only bluetoothd may ask; any error ends in a rejection, never in an approval
    if bluez_owner is None or sender != bluez_owner:
        invocation.return_dbus_error(REJECTED, "Not from bluetoothd")
        return
    try:
        handle(method, params.unpack(), invocation)
    except Exception as e:
        print(f"bt-agent.py: {method}:", e, file=sys.stderr)
        q = next((q for q in pending if q.invocation is invocation), None)
        if q:
            q.finish(False)
        elif method in ASKING:
            # No question open yet, so the request is still unanswered
            invocation.return_dbus_error(REJECTED, "Agent error")


def default_set(conn, result, _):
    try:
        conn.call_finish(result)
    except GLib.Error as e:
        print("bt-agent.py: RequestDefaultAgent:", e.message, file=sys.stderr)


def registered(conn, result, owner):
    try:
        conn.call_finish(result)
    except GLib.Error as e:
        if Gio.DBusError.get_remote_error(e) != "org.bluez.Error.AlreadyExists":
            print("bt-agent.py: RegisterAgent:", e.message, file=sys.stderr)
            return
    if owner != bluez_owner:
        return
    conn.call(BLUEZ, "/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent",
              GLib.Variant("(o)", (AGENT_PATH,)), None, Gio.DBusCallFlags.NO_AUTO_START, 5000, None, default_set, None)


def bluez_appeared(conn, name, owner):
    global bluez_owner
    reject_all()
    bluez_owner = owner
    # A (re)started bluetoothd knows no agent yet
    conn.call(BLUEZ, "/org/bluez", "org.bluez.AgentManager1", "RegisterAgent",
              GLib.Variant("(os)", (AGENT_PATH, CAPABILITY)), None, Gio.DBusCallFlags.NO_AUTO_START, 5000, None,
              registered, owner)


def bluez_vanished(conn, name):
    global bluez_owner
    bluez_owner = None
    reject_all()


def on_notif_signal(conn, sender, path, iface, member, params):
    # Only the current notification server, and only for the notification it showed
    if sender != notif_owner:
        return
    q = by_id.get(params[0])
    if q is None or q.owner != sender:
        return
    if member == "ActionInvoked":
        q.finish(params[1] == APPROVE)
    elif member == "NotificationClosed":
        q.finish(False)


def notif_appeared(conn, name, owner):
    global notif_owner, notif_subscription
    reject_all()
    if notif_subscription:
        session.signal_unsubscribe(notif_subscription)
    notif_owner = owner
    notif_subscription = session.signal_subscribe(owner, NOTIF, None, NOTIF_PATH, None,
                                                  Gio.DBusSignalFlags.NONE, on_notif_signal)


def notif_vanished(conn, name):
    global notif_owner, notif_subscription
    notif_owner = None
    if notif_subscription:
        session.signal_unsubscribe(notif_subscription)
        notif_subscription = 0
    reject_all()


def quit_signal(_=None):
    reject_all()
    if bluez_owner:
        try:
            system.call_sync(BLUEZ, "/org/bluez", "org.bluez.AgentManager1", "UnregisterAgent",
                             GLib.Variant("(o)", (AGENT_PATH,)), None, Gio.DBusCallFlags.NO_AUTO_START, 2000, None)
        except GLib.Error:
            pass
    loop.quit()
    return GLib.SOURCE_REMOVE


def single_instance():
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime:
        sys.exit("bt-agent.py: XDG_RUNTIME_DIR not set")
    fd = os.open(os.path.join(runtime, "bt-agent.lock"), os.O_RDWR | os.O_CREAT | os.O_CLOEXEC, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)  # another agent of this script is running
    return fd  # held until exit


def main():
    lock = single_instance()  # noqa: F841
    info = Gio.DBusNodeInfo.new_for_xml(AGENT_XML).interfaces[0]
    system.register_object(AGENT_PATH, info, method_call, None, None)
    for signum in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signum, quit_signal)
    Gio.bus_watch_name_on_connection(session, NOTIF, Gio.BusNameWatcherFlags.NONE, notif_appeared, notif_vanished)
    Gio.bus_watch_name_on_connection(system, BLUEZ, Gio.BusNameWatcherFlags.NONE, bluez_appeared, bluez_vanished)
    loop.run()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# Google Calendar events for the calendar popup (CalendarData.qml), from the secret iCal
# addresses in the keyring, one entry per calendar (n = 1, 2, ...):
#   secret-tool store --label="Google Kalender 1" service d-br3-gcal calendar 1
# Prints JSON {"fetched", "configured", "error", "events": [{start, end, allDay, title,
# location, calendar}]} with times in local time and writes it to ~/.cache/quickshell/gcal.json.
# A calendar that fails keeps its events from the cache; then "error" is set and the exit
# code is 1 (2 if no calendar is set up). The addresses are secret: they never go into argv,
# messages, the output or the cache.
# Usage: gcal.py [--back MONTHS] [--ahead MONTHS]   (window: whole months around today)
import argparse
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, datetime, timedelta, timezone
from functools import lru_cache
from zoneinfo import ZoneInfo

from dateutil.rrule import rruleset, rrulestr

SERVICE = "d-br3-gcal"
MAX_CALENDARS = 10
MAX_BYTES = 10 * 1024 * 1024
TIMEOUT = 15
TOTAL_TIMEOUT = 120  # seconds for the whole run, all calendars together
MAX_EVENTS = 20000
MAX_TEXT = 500
CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell")
CACHE = os.path.join(CACHE_DIR, "gcal.json")


class CalendarError(Exception):
    """Error with a message that is safe to show (never contains the address)."""


# ------------------------------------------------------------------ Keyring and download

def secret_urls():
    """Addresses from the keyring as {n: url}, n = 1, 2, ... until an entry is missing."""
    urls = {}
    for n in range(1, MAX_CALENDARS + 1):
        try:
            res = subprocess.run(["secret-tool", "lookup", "service", SERVICE, "calendar", str(n)],
                                 capture_output=True, text=True, timeout=10)
        except FileNotFoundError:
            raise CalendarError("secret-tool fehlt (Paket libsecret)") from None
        except subprocess.TimeoutExpired:
            raise CalendarError("Schlüsselbund antwortet nicht") from None
        url = res.stdout.strip()
        if res.returncode != 0 or not url:
            break
        urls[n] = url
    return urls


class HttpsOnlyRedirect(urllib.request.HTTPRedirectHandler):
    """Follow redirects only to https, so the address never goes out unencrypted."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urllib.parse.urlsplit(newurl).scheme != "https":
            raise CalendarError("Weiterleitung auf unverschlüsselte Adresse abgelehnt")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def download(url):
    """The .ics text. Exceptions of urllib can contain the address, so they are replaced."""
    parts = urllib.parse.urlsplit(url)
    if parts.scheme != "https" or not parts.hostname:
        raise CalendarError("ungültige Adresse (nur https)")
    opener = urllib.request.build_opener(HttpsOnlyRedirect)
    req = urllib.request.Request(url, headers={"User-Agent": "d-br3-gcal"})
    deadline = time.monotonic() + TIMEOUT
    chunks, size = [], 0
    try:
        with opener.open(req, timeout=TIMEOUT) as resp:
            while chunk := resp.read(65536):
                size += len(chunk)
                if size > MAX_BYTES:
                    raise CalendarError("Kalender zu groß")
                if time.monotonic() > deadline:
                    raise CalendarError("Zeitüberschreitung")
                chunks.append(chunk)
    except CalendarError:
        raise
    except urllib.error.HTTPError as e:
        raise CalendarError("Server meldet HTTP %d" % e.code) from None
    except TimeoutError:
        raise CalendarError("Zeitüberschreitung") from None
    except Exception:
        raise CalendarError("Netzwerkfehler") from None
    return b"".join(chunks).decode("utf-8", errors="replace")


# ------------------------------------------------------------------ iCalendar parsing

def unfold(text):
    """Content lines with folded continuation lines joined (RFC 5545 3.1)."""
    lines = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        elif raw:
            lines.append(raw)
    return lines


PARAM = re.compile(r';([^=;:]+)=("[^"]*"|[^;:]*)')


def parse_line(line):
    """(NAME, {PARAM: value}, value) or None. Colons inside quoted parameters don't count."""
    quoted = False
    for i, ch in enumerate(line):
        if ch == '"':
            quoted = not quoted
        elif ch == ":" and not quoted:
            head, value = line[:i], line[i + 1:]
            name = head.split(";", 1)[0].upper()
            params = {k.upper(): v.strip('"') for k, v in PARAM.findall(head)}
            return name, params, value
    return None


def unescape(value):
    return re.sub(r"\\(.)", lambda m: "\n" if m.group(1) in "nN" else m.group(1), value)


def components(lines):
    """Properties of every VEVENT as {NAME: [(params, value), ...]}; nested VALARMs are skipped."""
    events, stack, current = [], [], None
    for line in lines:
        parsed = parse_line(line)
        if not parsed:
            continue
        name, params, value = parsed
        if name == "BEGIN":
            stack.append(value.strip().upper())
            if stack[-1] == "VEVENT":
                current = {}
        elif name == "END":
            if stack and stack.pop() == "VEVENT" and current is not None:
                events.append(current)
                current = None
        elif current is not None and stack and stack[-1] == "VEVENT":
            current.setdefault(name, []).append((params, value))
    return events


@lru_cache(maxsize=None)
def zone(tzid):
    """ZoneInfo for an IANA name; None (= local time) for Windows or unknown names."""
    if not tzid:
        return None
    for key in (tzid, "/".join(tzid.strip("/").split("/")[-2:])):
        try:
            return ZoneInfo(key)
        except Exception:
            pass
    return None


DATETIME = re.compile(r"(\d{8})T(\d{6})(Z?)")


def parse_time(value, params):
    """date for all-day values, aware datetime for UTC/TZID, naive datetime (local) otherwise."""
    value = value.strip()
    if params.get("VALUE", "").upper() == "DATE" or re.fullmatch(r"\d{8}", value):
        return datetime.strptime(value[:8], "%Y%m%d").date()
    m = DATETIME.fullmatch(value)
    if not m:
        raise ValueError("bad date")
    dt = datetime.strptime(m.group(1) + m.group(2), "%Y%m%d%H%M%S")
    if m.group(3):
        return dt.replace(tzinfo=timezone.utc)
    tz = zone(params.get("TZID"))
    return dt.replace(tzinfo=tz) if tz else dt


DURATION = re.compile(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?")


def parse_duration(value):
    m = DURATION.fullmatch(value.strip())
    if not m:
        raise ValueError("bad duration")
    w, d, h, mi, s = (int(x or 0) for x in m.groups()[1:])
    delta = timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)
    return -delta if m.group(1) == "-" else delta


def is_date(x):
    return type(x) is date


def to_local(x):
    """Naive local datetime for any date/datetime (all-day dates at midnight)."""
    if is_date(x):
        return datetime.combine(x, datetime.min.time())
    if x.tzinfo is not None:
        return x.astimezone().replace(tzinfo=None)
    return x


def like(x, ref):
    """x in the same form as the datetime ref (naive or aware), so the two can be compared."""
    if is_date(x):
        return datetime.combine(x, ref.timetz())
    if ref.tzinfo is not None and x.tzinfo is None:
        # Naive values are local time (floating or unknown zone)
        return x.astimezone(ref.tzinfo)
    if ref.tzinfo is None and x.tzinfo is not None:
        return to_local(x)
    return x


def times(props, name):
    """All values of a (comma separated, possibly repeated) date property like EXDATE."""
    out = []
    for params, value in props.get(name, []):
        for part in value.split(","):
            try:
                # Periods (RDATE;VALUE=PERIOD) count with their start
                out.append(parse_time(part.split("/")[0], params))
            except ValueError:
                pass
    return out


def build_rule(value, dtstart):
    """dateutil rule for an RRULE value, with UNTIL in the form dateutil wants for dtstart."""
    parts = []
    for part in value.strip().split(";"):
        key, _, val = part.partition("=")
        key = key.upper()
        if key == "INTERVAL" and not (val.isascii() and val.isdigit() and int(val) >= 1):
            raise ValueError("bad interval")
        if key == "FREQ" and val.upper() in ("SECONDLY", "MINUTELY"):
            raise ValueError("frequency too high")
        if key == "UNTIL":
            until = parse_time(val, {})
            if is_date(until):
                # Inclusive: the whole last day in the zone of the series
                until = datetime.combine(until, datetime.max.time().replace(microsecond=0), dtstart.tzinfo)
            until = like(until, dtstart)
            if until.tzinfo is not None:
                val = until.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
            else:
                val = until.strftime("%Y%m%dT%H%M%S")
        parts.append(key + "=" + val)
    return rrulestr(";".join(parts), dtstart=dtstart)


def text(props, name):
    if name not in props:
        return ""
    return unescape(props[name][0][1]).strip()[:MAX_TEXT]


def expand(ics, calendar, win_start, win_end):
    """Events of one calendar that overlap [win_start, win_end) (naive local datetimes)."""
    events = components(unfold(ics))
    # Moved or changed single instances replace that instance of their series
    overrides = {}
    for props in events:
        if "RECURRENCE-ID" in props:
            try:
                rid = parse_time(props["RECURRENCE-ID"][0][1], props["RECURRENCE-ID"][0][0])
            except ValueError:
                continue
            overrides.setdefault(text(props, "UID"), set()).add(to_local(rid))

    out = []
    for props in events:
        if text(props, "STATUS").upper() == "CANCELLED" or "DTSTART" not in props:
            continue
        try:
            start = parse_time(props["DTSTART"][0][1], props["DTSTART"][0][0])
            all_day = is_date(start)
            if "DTEND" in props:
                end = parse_time(props["DTEND"][0][1], props["DTEND"][0][0])
                if all_day and not is_date(end):
                    end = end.date()
                elif not all_day and is_date(end):
                    end = like(end, start)
                duration = end - start
            elif "DURATION" in props:
                duration = parse_duration(props["DURATION"][0][1])
            else:
                duration = timedelta(days=1) if all_day else timedelta(0)
        except (ValueError, TypeError, OverflowError):
            continue
        if all_day:
            # DTEND is exclusive; at least the start day
            duration = max(timedelta(days=round(duration.total_seconds() / 86400)), timedelta(days=1))
        duration = max(duration, timedelta(0))

        info = {"allDay": all_day, "title": text(props, "SUMMARY") or "(Ohne Titel)",
                "location": text(props, "LOCATION"), "calendar": calendar}

        # Recurrence works on datetimes; all-day events at midnight
        ref = datetime.combine(start, datetime.min.time()) if all_day else start
        starts = [ref]
        if ("RRULE" in props or "RDATE" in props) and "RECURRENCE-ID" not in props:
            try:
                rset = rruleset()
                for _, value in props.get("RRULE", []):
                    rset.rrule(build_rule(value, ref))
                rset.rdate(ref)
                for t in times(props, "RDATE"):
                    rset.rdate(like(t, ref))
                for t in times(props, "EXDATE"):
                    rset.exdate(like(t, ref))
                lo, hi = like(win_start - duration, ref), like(win_end, ref)
                starts = rset.between(lo, hi, inc=True)
            except (ValueError, TypeError, OverflowError):
                pass
            skip = overrides.get(text(props, "UID"), set())
            starts = [s for s in starts if to_local(s) not in skip]

        for s in starts:
            ls = to_local(s)
            # End from the occurrence in its own zone, so DST changes keep the wall time
            le = to_local(s + duration)
            if le > win_start and ls < win_end:
                out.append(dict(info, start=ls.isoformat(timespec="seconds"), end=le.isoformat(timespec="seconds")))
                if len(out) >= MAX_EVENTS:
                    return out
    return out


# ------------------------------------------------------------------ Cache and main

def read_cache():
    try:
        with open(CACHE, encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict) and isinstance(data.get("events"), list):
            return data
    except (OSError, ValueError):
        pass
    return {"fetched": 0, "events": []}


def write_cache(data):
    """Atomic write, directory 0700 and file 0600: the events are private."""
    os.makedirs(CACHE_DIR, mode=0o700, exist_ok=True)
    os.chmod(CACHE_DIR, 0o700)
    fd, tmp = tempfile.mkstemp(dir=CACHE_DIR, prefix=".gcal-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, CACHE)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def month_start(today, offset):
    y, m = divmod(today.year * 12 + today.month - 1 + offset, 12)
    return datetime(y, m + 1, 1)


def run(back, ahead):
    cache = read_cache()
    today = date.today()
    win_start, win_end = month_start(today, -back), month_start(today, ahead + 1)
    result = {"fetched": cache.get("fetched", 0), "configured": True, "error": "",
              "rangeStart": win_start.isoformat(), "rangeEnd": win_end.isoformat(), "events": []}

    try:
        urls = secret_urls()
    except CalendarError as e:
        result.update(error=str(e), events=cache["events"])
        return result, 1
    if not urls:
        result.update(configured=False, events=cache["events"])
        return result, 2

    errors, events, ok = [], [], False
    for n, url in urls.items():
        try:
            events += expand(download(url), n, win_start, win_end)
            ok = True
        except CalendarError as e:
            errors.append("Kalender %d: %s" % (n, e))
            # Keep what this calendar had last time
            events += [ev for ev in cache["events"] if isinstance(ev, dict) and ev.get("calendar") == n]
    events.sort(key=lambda e: (str(e.get("start")), not e.get("allDay")))
    result.update(events=events[:MAX_EVENTS], error="; ".join(errors))
    if ok:
        result["fetched"] = int(time.time())
        try:
            write_cache(result)
        except OSError:
            result["error"] = "; ".join(errors + ["Cache nicht schreibbar"])
    return result, 1 if result["error"] else 0


class Deadline(BaseException):
    """Raised by the alarm; a BaseException so the broad except Exception clauses don't eat it."""


def main():
    ap = argparse.ArgumentParser(description="Google Calendar events as JSON for the calendar popup.")
    ap.add_argument("--back", type=int, default=1, choices=range(0, 25), metavar="MONTHS",
                    help="months before the current one (default 1)")
    ap.add_argument("--ahead", type=int, default=6, choices=range(0, 37), metavar="MONTHS",
                    help="months after the current one (default 6)")
    args = ap.parse_args()

    def on_alarm(signum, frame):
        raise Deadline

    signal.signal(signal.SIGALRM, on_alarm)
    signal.alarm(TOTAL_TIMEOUT)
    try:
        result, code = run(args.back, args.ahead)
        signal.alarm(0)
    except Deadline:
        # The old cache stays: write_cache replaces it atomically or not at all
        result = read_cache()
        result.update(configured=True, error="Zeitüberschreitung")
        code = 1
    except Exception as e:
        # No traceback: messages of unexpected errors could contain the address
        signal.alarm(0)
        result = read_cache()
        result.update(configured=True, error="interner Fehler (%s)" % type(e).__name__)
        code = 1
    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    if result.get("error"):
        print("gcal: " + result["error"], file=sys.stderr)
    sys.exit(code)


if __name__ == "__main__":
    main()

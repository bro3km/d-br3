#!/usr/bin/env bash
# Lock the screen (quickshell lock screen). The marker makes the shell lock again right away
# after a restart or crash; if it is not running, it is started.
# --wait: used before suspend (swayidle). Exits 0 only once qs confirms the lock (isLocked).
# swayidle ignores the exit code and logind suspends anyway after its inhibit delay (5 s), so
# everything here ends within ~4.4 s (last poll may overrun the deadline by 0.6 s): if qs answers
# "false", the lock command is sent again; if it is not confirmed in time, qs is killed and started
# again, and the new one locks because of the marker (at the latest right after waking up).
# Locking comes before a single instance: if qs cannot be identified, one is started without a kill.
set -u
flag="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/quickshell-locked"
# Written, not touched: after unlocking the marker stays and says "unlocked" (Lock.qml)
mark() { echo locked >"$flag"; }
# Marker first, before anything that could hang or fail
mark
start=$(date +%s%3N)
# Only --wait has a deadline, so only there the lookup is limited and a stuck client killed
lock_limit=(timeout 1) list_limit=() ps_limit=()
if [ "${1:-}" = "--wait" ]; then
    lock_limit=(timeout -k 0.05 1) list_limit=(timeout -k 0.05 0.4) ps_limit=(timeout -k 0.05 0.2)
fi

# PID of the running instance of this config (empty if none or unknown); fails if qs list failed
instance() {
    local list pid failed=0
    list=$("${list_limit[@]}" qs list -j 2>/dev/null) || failed=1
    pid=$(printf '%s\n' "$list" | sed -n 's/.*"pid": *\([0-9]\+\).*/\1/p' | head -n 1)
    [ -n "$pid" ] && [ "$("${ps_limit[@]}" ps -o comm= -p "$pid" 2>/dev/null)" = "qs" ] && echo "$pid"
    return "$failed"
}
elapsed() { echo $(( $(date +%s%3N) - start )); }
# The answer of isLocked within <s>, empty without one. Only with exit 0 it is an answer.
is_locked() {
    local state
    state=$(timeout -k 0.05 "$1" qs ipc call lock isLocked 2>/dev/null) && echo "$state"
}
# Poll (at least once) until locked (exit 0, only exactly "true" counts) or until <ms> since the
# start. A "false" gets the lock command again (lost or refused), but not right away, as the
# compositor needs a moment to confirm, and not so late that it would break the deadline.
wait_locked() {
    local state now retry=$(( $(elapsed) + 600 ))
    while :; do
        state=$(is_locked 0.5)
        [ "$state" = "true" ] && exit 0
        sleep 0.1
        now=$(elapsed)
        [ "$now" -lt "$1" ] || break
        if [ "$state" = "false" ] && [ "$now" -ge "$retry" ] && [ "$now" -lt $(( $1 - 400 )) ]; then
            timeout -k 0.05 0.4 qs ipc call lock lock >/dev/null 2>&1
            retry=$(( now + 700 ))
        fi
    done
}

# A real IPC answer instead of pgrep: a hung qs (or any other process named qs) must not
# count as running. Start one only if there is no instance at all.
started=0
if ! "${lock_limit[@]}" qs ipc call lock lock >/dev/null 2>&1 && [ -z "$(instance)" ]; then
    # The lookup may have failed on a qs that is locked: no second one then
    [ "${1:-}" = "--wait" ] && [ "$(is_locked 0.5)" = "true" ] && exit 0
    mark
    setsid -f qs >/dev/null 2>&1
    started=1
fi
[ "${1:-}" = "--wait" ] || exit 0

# A freshly started qs gets the whole time, it locks by itself because of the marker
if [ "$started" = 1 ]; then
    wait_locked 3800
else
    wait_locked 1500
    # Fallback: qs hangs, is gone or does not lock. Kill it (the compositor stays locked
    # if it held the lock) and start a new one, which locks because of the marker.
    # Only a PID from a successful lookup is killed, without one qs is just started.
    pid=$(instance) || pid=""
    # Ask once more, the lookup takes a moment (shorter, to stay within the deadline)
    [ "$(is_locked 0.3)" = "true" ] && exit 0
    logger -t lock.sh "qs did not confirm the lock, restarting it"
    if [ -n "$pid" ]; then
        kill -TERM "$pid" 2>/dev/null
        for _ in 1 2 3 4 5; do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
        kill -0 "$pid" 2>/dev/null && kill -KILL "$pid"
    fi
    # Right before the start, the old qs could have replaced it when unlocking
    mark
    setsid -f qs >/dev/null 2>&1
    wait_locked 3800
fi
logger -t lock.sh "screen not confirmed locked before suspend"
exit 1

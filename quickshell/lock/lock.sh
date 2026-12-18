#!/usr/bin/env bash
# Lock the screen (quickshell lock screen). The marker makes the shell lock again right away
# after a restart or crash; if it is not running, it is started.
# --wait: used before suspend (swayidle). Exits 0 only once qs confirms the lock (isLocked).
# swayidle ignores the exit code and logind suspends anyway after its inhibit delay (5 s), so
# everything here ends within ~4.4 s (last poll may overrun the deadline by 0.6 s): if qs answers
# "false", the lock command is sent again; if it is not confirmed in time, qs is killed and started
# again, and the new one locks because of the marker (at the latest right after waking up).
# Locking comes before a single instance: if qs cannot be identified, one is started without a kill.
# But never next to one that was identified: a new one starts only once the killed qs is gone,
# and starts are serialized over all lock.sh calls, so parallel calls start just one.
set -u
flag="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/quickshell-locked"
# Writes <text> to <file> through a new file and a rename: a symlink there is replaced, never followed
put() {
    local tmp
    tmp=$(mktemp "$1.XXXXXX" 2>/dev/null) || return 1
    { printf '%s\n' "$2" >"$tmp" && mv -fT -- "$tmp" "$1"; } 2>/dev/null || { rm -f -- "$tmp"; return 1; }
}
# Written, not touched: after unlocking the marker stays and says "unlocked" (Lock.qml)
mark() { put "$flag" locked; }
# Marker first, before anything that could hang or fail
mark
start=$(date +%s%3N)
# When a lock.sh last started qs (ms), so a parallel call doesn't start a second one
stamp="$flag-start"
# Only --wait has a deadline, so only there the lookup is limited and a stuck client killed
lock_limit=(timeout 1) list_limit=() ps_limit=()
if [ "${1:-}" = "--wait" ]; then
    lock_limit=(timeout -k 0.05 1) list_limit=(timeout -k 0.05 0.4) ps_limit=(timeout -k 0.05 0.2)
fi

# PIDs of the running instances of this config, one per line (empty if none or unknown);
# fails if qs list failed
instance() {
    local list pids pid comm failed=0
    list=$("${list_limit[@]}" qs list -j 2>/dev/null) || failed=1
    pids=$(printf '%s\n' "$list" | sed -n 's/.*"pid": *\([0-9]\+\).*/\1/p' | head -n 16)
    [ -n "$pids" ] && "${ps_limit[@]}" ps -o pid=,comm= -p "${pids//$'\n'/,}" 2>/dev/null |
        while read -r pid comm; do [ "$comm" = "qs" ] && echo "$pid"; done
    return "$failed"
}
elapsed() { echo $(( $(date +%s%3N) - start )); }
# The answer of isLocked within <s>, empty without one. Only with exit 0 it is an answer.
# An answer with a NUL byte (bash would drop it, so "tr\0ue" would read as "true") or of 64
# characters or more is no answer, so anything but a clean "true"/"false" is not confirmed.
# read stops at the first NUL (exit 0) or after 64 characters (exit 0), else at the end (exit 1)
is_locked() {
    local state
    state=$(set -o pipefail
        timeout -k 0.05 "$1" qs ipc call lock isLocked 2>/dev/null |
            { IFS= read -r -d '' -n 64 answer && exit 1; printf '%s' "$answer"; }) && echo "$state"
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
# Succeeds once <pid> is gone (a zombie counts as gone), checks for at most <n> × 0.1 s
gone() {
    local state n=$2
    while :; do
        kill -0 "$1" 2>/dev/null || return 0
        state=$(sed -n 's/.*) \(.\) .*/\1/p' "/proc/$1/stat" 2>/dev/null)
        [ "$state" = Z ] && return 0
        [ "$n" -gt 0 ] || return 1
        n=$(( n - 1 ))
        sleep 0.1
    done
}
# Serializes killing/starting over all lock.sh calls: flock (fd 9) on the runtime dir itself, so
# there is no file to create or follow, and the kernel drops it when the holder dies (nothing
# stale, no PID that could be reused). Exit 1 only if a living lock.sh still holds it after <s>:
# that one is killing/starting qs. Without flock or the dir, it goes on: locking comes first.
take_guard() {
    command -v flock >/dev/null 2>&1 || return 0
    exec 9<"${flag%/*}" || return 0
    flock -w "$1" 9 || [ $? != 1 ]
}
# Kill <pid>… (TERM, then KILL) and start a new qs once all of them are gone. Waits at most <s>
# for a parallel lock.sh; that one, or one that started qs in the last 4 s, already does the job.
# Fails (logged) if a killed qs still lives, then nothing is started.
# A subshell, so the flock goes away right when it ends.
restart() (
    local limit=$1 pid last=0 now rc=0
    shift
    if ! take_guard "$limit" 2>/dev/null; then
        logger -t lock.sh "another lock.sh is restarting qs, leaving it to that one"
        return 0
    fi
    { read -r last <"$stamp"; } 2>/dev/null
    [[ $last =~ ^[0-9]{1,15}$ ]] || last=0
    now=$(date +%s%3N)
    if [ "$now" -lt "$last" ] || [ $(( now - last )) -ge 4000 ]; then
        for pid in "$@"; do kill -TERM "$pid" 2>/dev/null; done
        for pid in "$@"; do
            gone "$pid" 5 && continue
            kill -KILL "$pid" 2>/dev/null
            gone "$pid" 5 && continue
            logger -t lock.sh "old qs ($pid) is still running after SIGKILL, not starting a second one"
            rc=1
            break
        done
        if [ "$rc" = 0 ]; then
            # Right before the start, the old qs could have replaced it when unlocking
            mark
            # Without fd 9, or qs would hold the flock for its whole life
            setsid -f qs 9<&- >/dev/null 2>&1
            put "$stamp" "$(date +%s%3N)"
        fi
    fi
    return "$rc"
)

# A real IPC answer instead of pgrep: a hung qs (or any other process named qs) must not
# count as running. Start one only if there is no instance at all.
started=0
if ! "${lock_limit[@]}" qs ipc call lock lock >/dev/null 2>&1 && [ -z "$(instance)" ]; then
    # The lookup may have failed on a qs that is locked: no second one then
    [ "${1:-}" = "--wait" ] && [ "$(is_locked 0.5)" = "true" ] && exit 0
    restart 1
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
    # Only PIDs from a successful lookup are killed, without one qs is just started.
    pids=$(instance) || pids=""
    # Ask once more, the lookup takes a moment (shorter, to stay within the deadline)
    [ "$(is_locked 0.3)" = "true" ] && exit 0
    logger -t lock.sh "qs did not confirm the lock, restarting it"
    # shellcheck disable=SC2086 # one PID per word
    restart 0.5 $pids || exit 1
    wait_locked 3800
fi
logger -t lock.sh "screen not confirmed locked before suspend"
exit 1

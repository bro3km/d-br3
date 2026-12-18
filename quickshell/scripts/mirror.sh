#!/usr/bin/env bash
# Runs scrcpy for the phone panel (Phone.qml). Started detached, so the mirror keeps running
# when quickshell reloads. A failed start or a lost device shows a notification with
# scrcpy's last error line instead of failing silently.
# Usage: mirror.sh <scrcpy arguments>   (e.g. -d or --tcpip=192.168.1.20)
set -uo pipefail

# notify-send bodies are markup: escape what comes from outside
esc() {
    # Replacements quoted: with patsub_replacement (bash 5.2) a bare & means the match
    local s=${1//&/"&amp;"}
    s=${s//</"&lt;"}
    s=${s//>/"&gt;"}
    s=${s//\"/"&quot;"}
    printf '%s' "${s//\'/"&#39;"}"
}

# Only stderr is kept (errors), the normal log goes nowhere
err=$(scrcpy "$@" 2>&1 >/dev/null)
code=$?
[ "$code" -eq 0 ] && exit 0

msg=$(grep '^ERROR:' <<<"$err" | tail -n 1)
msg=${msg#ERROR:}
msg=${msg# }
msg=${msg:0:300}
notify-send -a "Phone" -- "Mirror failed" "$(esc "${msg:-scrcpy exited with code $code}")"
exit "$code"

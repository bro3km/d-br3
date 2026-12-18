#!/usr/bin/env bash
# Connects to a Wi-Fi that needs a username and a password (WPA-Enterprise / 802.1X,
# e.g. eduroam or a company network). Uses PEAP + MSCHAPv2, the most common setup.
# The server certificate is checked against the system CAs and the domain (required).
# Usage: wifi-eap.sh <ssid> <username> <domain>   (the password comes on stdin, so it never
# shows up in the process list)
set -uo pipefail

ssid=$1
user=$2
domain=${3:-}
IFS= read -r pass || true

# notify-send bodies are markup: escape what comes from outside
esc() {
    # Replacements quoted: with patsub_replacement (bash 5.2) a bare & means the match
    local s=${1//&/"&amp;"}
    s=${s//</"&lt;"}
    s=${s//>/"&gt;"}
    s=${s//\"/"&quot;"}
    printf '%s' "${s//\'/"&#39;"}"
}

fail() {
    notify-send -a "Wi-Fi" -u critical "Could not connect to $(esc "$ssid")" "$(esc "$1")"
    [ -n "${uuid:-}" ] && nmcli connection delete uuid "$uuid" >/dev/null 2>&1
    exit 1
}

# Without the domain any certificate from a system CA would pass, so it is required
# (spaces around it removed, only spaces count as none)
domain=${domain#"${domain%%[![:space:]]*}"}
domain=${domain%"${domain##*[![:space:]]}"}
[ -n "$domain" ] ||
    fail "A domain is required to check the server certificate (e.g. from your IT or the network's setup page)."
check=(802-1x.system-ca-certs yes 802-1x.domain-suffix-match "$domain")

out=$(nmcli connection add type wifi con-name "$ssid" ssid "$ssid" \
    wifi-sec.key-mgmt wpa-eap \
    802-1x.eap peap 802-1x.phase2-auth mschapv2 \
    "${check[@]}" \
    802-1x.identity "$user" 2>&1) || fail "$out"
uuid=$(sed -n 's/.*(\([0-9a-f-]\{36\}\)).*/\1/p' <<<"$out")
[ -n "$uuid" ] || fail "$out"

# Set the password through nmcli's editor on stdin instead of the command line
printf 'set 802-1x.password %s\nsave persistent\nquit\n' "$pass" |
    nmcli connection edit uuid "$uuid" >/dev/null 2>&1 || fail "Could not save the password."

out=$(nmcli --wait 45 connection up uuid "$uuid" 2>&1) ||
    fail "Wrong username or password, or the server certificate is not trusted (private CA)? Some networks also need other settings (e.g. TTLS or a certificate): run nm-connection-editor."

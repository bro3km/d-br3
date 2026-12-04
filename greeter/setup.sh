#!/bin/bash
# Login with the look of the lock screen (quickshell/greeter.qml) through greetd. Replaces ly
# and GDM and removes the GNOME desktop; the GNOME apps stay.
# Run again after changing the lock screen (the login uses a copy) or after installing Howdy.
# Usage: sudo ./greeter/setup.sh
# If the login doesn't come up: Ctrl+Alt+F2 gives a text login, `sudo systemctl disable greetd`
# and `sudo systemctl enable ly@tty1` bring the old one back (if ly is still installed).
set -euo pipefail

[ "$(id -u)" = 0 ] || { echo "Please run with sudo: sudo $0"; exit 1; }
user=${SUDO_USER:-}
[ -n "$user" ] && [ "$user" != root ] || { echo "Run it with sudo from your own user."; exit 1; }
home=$(getent passwd "$user" | cut -d: -f6)
repo=$(cd "$(dirname "$0")/.." && pwd)
share=/usr/share/d-br3-greeter
state=/var/lib/d-br3-greeter

echo "==> greetd"
pacman -S --needed --noconfirm greetd

echo "==> Login files in $share (the greeter user can't read your home folder)"
mkdir -p "$share"
rm -rf "$share/quickshell"
cp -r "$repo/quickshell" "$share/quickshell"
install -m 644 "$repo/greeter/niri.kdl" "$share/niri.kdl"
chmod -R a+rX "$share"

echo "==> Wallpaper, accent colour and face unlock for the login in $state"
install -d -o "$user" -g "$user" -m 755 "$state"
printf '%s\n' "$user" > "$state/user"
chown "$user:$user" "$state/user"
sudo -u "$user" HOME="$home" sh "$repo/quickshell/scripts/greeter-sync.sh"

echo "==> /etc/greetd/config.toml and /etc/pam.d/greetd{,-greeter} (originals kept as .orig)"
[ -f /etc/greetd/config.toml.orig ] || cp /etc/greetd/config.toml /etc/greetd/config.toml.orig
cat > /etc/greetd/config.toml <<EOF
# Written by d-br3 greeter/setup.sh
[terminal]
vt = 1

[default_session]
command = "dbus-run-session niri -c $share/niri.kdl"
user = "greeter"
EOF
[ -f /etc/pam.d/greetd.orig ] || cp /etc/pam.d/greetd /etc/pam.d/greetd.orig
install -m 644 "$repo/greeter/pam-greetd" /etc/pam.d/greetd
install -m 644 "$repo/greeter/pam-greetd-greeter" /etc/pam.d/greetd-greeter

echo "==> Login manager: greetd instead of ly / GDM (takes effect after a reboot)"
systemctl disable ly@tty1.service gdm.service 2>/dev/null || true
systemctl enable greetd.service

echo "==> Remove the GNOME desktop (apps like Nautilus, Calculator, Camera stay)"
remove=()
for p in gdm gnome-shell mutter gnome-session gnome-settings-daemon gnome-control-center tecla gnome-remote-desktop ly; do
    pacman -Q "$p" >/dev/null 2>&1 && remove+=("$p")
done
if [ ${#remove[@]} -gt 0 ]; then
    # Only installed for GNOME, but useful on their own (zip files, Thunderbolt docks)
    for p in unzip bolt; do pacman -Q "$p" >/dev/null 2>&1 && pacman -D --asexplicit "$p" >/dev/null; done
    pacman -Rs "${remove[@]}"
fi

echo
echo "Done. Reboot to see the new login."

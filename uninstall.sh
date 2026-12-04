#!/usr/bin/env bash
# Undo install.sh: remove the config links into this repo and restore the newest backups.
# Packages stay installed unless --packages is given (only the d-br3 specific ones are
# removed, never system packages like pipewire, networkmanager or python).
#
# Usage: ./uninstall.sh [-y] [--packages]
#   -y, --yes    don't ask anything (pacman runs with --noconfirm)
#   --packages   also remove niri, quickshell, kitty, fuzzel, ...
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}

# Keep in sync with install.sh
LINKS=(fuzzel kitty niri nvim quickshell gtk-3.0/settings.ini gtk-4.0/settings.ini
    systemd/user/swayidle-lock.service systemd/user/niri.service.d/swayidle-lock.conf)
NM_APPLET_HIDE="$CONFIG/autostart/nm-applet.desktop"
NM_APPLET_MARKER="# d-br3: the bar has its own network indicator"

PACKAGES=(niri quickshell xwayland-satellite kitty fuzzel swaybg swayidle
    wl-mirror brightnessctl playerctl)

YES=0
REMOVE_PACKAGES=0
for arg in "$@"; do
    case "$arg" in
        -y|--yes) YES=1 ;;
        --packages) REMOVE_PACKAGES=1 ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (see --help)" >&2; exit 1 ;;
    esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

if [[ $EUID -eq 0 ]]; then
    echo "Run this as your normal user, not as root (sudo is used where needed)." >&2
    exit 1
fi

if [[ $YES -eq 0 ]]; then
    echo "This removes the config links from $CONFIG into $REPO and restores the backups."
    [[ $REMOVE_PACKAGES -eq 1 ]] && echo "It also removes these packages: ${PACKAGES[*]}"
    read -rp "Continue? [y/N] " answer
    [[ $answer =~ ^[YyJj] ]] || exit 0
fi

step "Removing config links"
for path in "${LINKS[@]}"; do
    dst="$CONFIG/$path"
    # Only touch links that point into this repo, never real files or other links.
    if [[ -L $dst && $(readlink -f "$dst") == "$REPO/"* ]]; then
        rm "$dst"
        echo "removed   $dst"
        backup=$(compgen -G "$dst.bak-d-br3-*" | sort | tail -n 1 || true)
        if [[ -n $backup ]]; then
            mv "$backup" "$dst"
            echo "restored  $backup -> $dst"
        fi
    else
        echo "skipped   $dst (not a link into $REPO)"
    fi
done
# Forget the removed drop-ins and swayidle-lock.service, a running one stays until logout
# (|| true: no user manager e.g. in a chroot).
systemctl --user daemon-reload || true

if [[ -f $NM_APPLET_HIDE ]] && grep -qxF "$NM_APPLET_MARKER" "$NM_APPLET_HIDE"; then
    rm "$NM_APPLET_HIDE"
    echo "removed   nm-applet autostart override"
fi

if [[ $REMOVE_PACKAGES -eq 1 ]]; then
    step "Removing packages"
    installed=()
    for p in "${PACKAGES[@]}"; do
        pacman -Q "$p" >/dev/null 2>&1 && installed+=("$p")
    done
    if [[ ${#installed[@]} -gt 0 ]]; then
        NOCONFIRM=()
        [[ $YES -eq 1 ]] && NOCONFIRM=(--noconfirm)
        sudo pacman -Rns "${NOCONFIRM[@]}" "${installed[@]}"
    else
        echo "none of them are installed"
    fi
fi

step "Done"
echo "Older backups (*.bak-d-br3-*) are kept in $CONFIG, delete them by hand if not needed."
[[ ${XDG_CURRENT_DESKTOP:-} == niri ]] \
    && echo "You are still in a $XDG_CURRENT_DESKTOP session: log out to leave it."
exit 0

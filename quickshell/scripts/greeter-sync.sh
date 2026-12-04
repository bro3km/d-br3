#!/bin/sh
# Copies what the login (greeter.qml) shows into /var/lib/d-br3-greeter, which the greeter user
# can read (the home folder is private): the wallpaper (downscaled), its accent colour and
# whether face unlock is on. Called after a wallpaper change (Wallpaper.qml) and F8 (Face.qml).
# Does nothing until greeter/setup.sh has created the folder.
dir=/var/lib/d-br3-greeter
state=$HOME/.local/state/quickshell
[ -w "$dir" ] || exit 0

wall=$(readlink -f "$state/wallpaper")
if [ -f "$wall" ] && [ "$(cat "$dir/wallpaper.src" 2>/dev/null)" != "$wall" ]; then
    magick "$wall[0]" -auto-orient -resize '2560x1600^' -quality 90 "$dir/wallpaper.tmp.jpg" &&
        mv "$dir/wallpaper.tmp.jpg" "$dir/wallpaper.jpg" &&
        printf '%s\n' "$wall" > "$dir/wallpaper.src"
fi
[ -f "$state/accent" ] && cp "$state/accent" "$dir/accent"
if [ -e "$state/face-unlock" ]; then touch "$dir/face-unlock"; else rm -f "$dir/face-unlock"; fi

#!/bin/sh
# Power menu for the quickshell power button, using fuzzel as a picker.

choice=$(printf '%s\n' "Lock" "Log Out" "Suspend" "Restart" "Power Off" |
    fuzzel --dmenu --prompt "Power: " --lines 5 --width 20)

case "$choice" in
    "Lock")      ~/.config/quickshell/lock/lock.sh ;;
    "Log Out")
        if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && [ -z "${NIRI_SOCKET:-}" ]; then
            hyprctl dispatch 'hl.dsp.exit()'
        else
            niri msg action quit --skip-confirmation
        fi ;;
    "Suspend")   systemctl suspend ;;
    "Restart")   systemctl reboot ;;
    "Power Off") systemctl poweroff ;;
esac

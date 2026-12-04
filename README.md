<div align="center">

# d-br3

**`Personal Dotfiles for my laptop`** \
`niri` · `quickshell` · `kitty` \
Arch Linux
</div>

---

## Install

```sh
git clone https://github.com/bro3km/d-br3 ~/d-br3 && cd ~/d-br3
./install.sh            # -y to skip all questions
```
```sh
./uninstall.sh          # restores the backups, --packages also removes the packages
```

**Optional**
Login screen (greetd)
```sh
sudo ./greeter/setup.sh # the text login on Ctrl+Alt+F2 is the fallback 
```

## Keys

| Key | Action |
|---|---|
| <kbd>Super</kbd> <kbd>Space</kbd> | App launcher |
| <kbd>Super</kbd> <kbd>Return</kbd> | Terminal |
| <kbd>Super</kbd> <kbd>Tab</kbd> | Workspace overview |
| <kbd>Super</kbd> <kbd>#</kbd> / <kbd>F12</kbd> | All keybinds |
| <kbd>Ctrl</kbd> <kbd>Super</kbd> <kbd>T</kbd> | Change wallpaper |
| <kbd>Super</kbd> <kbd>Shift</kbd> <kbd>S</kbd> | Screenshot area |
| <kbd>Super</kbd> <kbd>N</kbd> | Do not disturb |
| <kbd>Super</kbd> <kbd>L</kbd> | Lock |

## Layout

```
niri/         compositor config (conf.d/) and helper scripts
quickshell/   bar, notifications, lock screen, greeter, scripts/
greeter/      greetd setup for the login screen
kitty/ fuzzel/ nvim/ gtk-*/ spicetify/   app configs
systemd/      user units (idle lock)
```

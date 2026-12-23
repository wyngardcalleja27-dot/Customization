# Smooth desktop on Linux Mint Cinnamon

Goal: make a Mint Cinnamon PC feel like my Hyprland + Caelestia desktop: fluid animations, blur, rounded corners, a clean home screen, hot corners and Super-key shortcuts. It stays on Cinnamon; nothing here replaces the desktop.

**Two ways to use this file**

- **With Claude Code on the Mint PC:** copy this whole folder there, run `claude` inside it, and paste the prompt below.
- **By hand:** follow Parts 1 to 7 in order.

Extension and package details were checked in December 2026 against Mint 27 (Cinnamon 6.8). They have not been run on a real Mint PC.

---

## Prompt to paste

```text
Read GUIDE.md in this folder and set up this Linux Mint Cinnamon PC to match it.

- First check the Mint version, Cinnamon version, session type (X11 or Wayland), GPU and RAM, and tell me about anything in the guide that won't work here.
- Do Part 1 (backup) before changing anything. Confirm the backup file isn't empty.
- Work one part at a time. After each part, tell me what to look at and wait for my OK.
- Confirm each gsettings key exists before setting it. If one differs on this version, find the right one instead of guessing.
- Enable extensions one at a time. If one causes errors, disable it and tell me.
- Keep my existing custom shortcuts. If one clashes with the guide, ask me.
- Ask before using sudo or adding any software source. Don't replace Cinnamon or the login screen.
- Part 7 is optional. Ask me before starting it.
- Finish with a list of what works, what doesn't, and how to undo everything.
```

---

## What to expect

| On Hyprland | On Cinnamon | Match |
|---|---|---|
| Window open/close animations | Burn My Windows extension | Good, different style |
| Workspace slide | Built in; 1:1 touchpad swipes on 6.8 | Good |
| Blur | Blur Cinnamon extension | Good |
| Rounded corners, coloured borders | Rounded Corners extension | Good |
| Caelestia bar and launcher | Floating panel or dock, plus a launcher | Partial |
| Hot corners | Built in | Full |
| Super-key shortcuts | Built in | Nearly full |
| Automatic tiling | Snapping with Super+arrows, gTile grid | Partial |
| Colours generated from the wallpaper | Not built in; pick an accent by hand | Weak |
| App wheel, wallpaper picker | Possible, but needs building (Part 7) | Experimental |

**Version:** Mint 27 is the best choice. Rounded Corners recommends Cinnamon 6.8 because of a video memory leak on older versions, and 6.8 is where Wayland became fully supported. Mint 22 also works for Parts 1 to 6, minus a few effects.

---

## Part 1: Check and back up

```bash
cat /etc/linuxmint/info; cinnamon --version; echo "$XDG_SESSION_TYPE"
lspci | grep -iE 'vga|3d'; free -h

mkdir -p ~/cinnamon-backup
dconf dump /org/cinnamon/ > ~/cinnamon-backup/cinnamon.dconf
cp -r ~/.config/cinnamon ~/cinnamon-backup/config-cinnamon
ls -l ~/cinnamon-backup      # cinnamon.dconf must not be 0 bytes
```

Also take a Timeshift snapshot.

## Part 2: Look

```bash
sudo apt install papirus-icon-theme bibata-cursor-theme
```

In **System Settings > Themes**:

- Icons: Papirus-Light or Papirus-Dark
- Cursor: Bibata-Modern-Ice, size 24
- Applications and Desktop: a matching Mint-Y pair, light or dark
- Font (in **Font Selection**): Rubik, from Google Fonts, copied to `~/.local/share/fonts`

**Home screen**

- Turn off desktop icons in **System Settings > Desktop**.
- Use a clean wallpaper at your screen's resolution or higher.
- Optional: one clock or weather desklet. More than two looks busy.

**Panel** (choose one)

- *Floating bar:* keep the standard panel and add this under custom panel CSS in Blur Cinnamon:
  `border-radius: 20px; margin-left: 100px; margin-right: 100px;`
- *Dock:* the **Centered Cinnamon Dock** extension. Blur Cinnamon supports it directly.

My bar hides until hovered. To copy that, set the panel to auto-hide in **Panel settings**.

## Part 3: Animations and blur

Install from **System Settings > Extensions > Download**. Enable them one at a time, in this order.

| Extension | ID | Start with |
|---|---|---|
| Blur Cinnamon | `BlurCinnamon@klangman` | Dual Kawase blur (the lightest good one). Enable it for panels, menus, notifications, Alt-Tab and Expo |
| Rounded Corners | `RoundedCorners@klangman` | Radius 15, 1px border, soft shadow, maximized windows left square |
| Burn My Windows | `CinnamonBurnMyWindows@klangman` | Open: Glide. Close: Apparition or Glide. Minimize: Magic Lamp |
| gTile (optional) | `gTile@shuairan` | Grid tiling with the keyboard. Its listed versions are old, so test it |

**Timing to aim for**, taken from my Hyprland settings:

| Animation | Time |
|---|---|
| Window open | 500 ms, fast start and soft landing |
| Window close | 300 ms |
| Workspace switch | 500 ms |

If that feels slow, use 250 to 300 ms for opening and 200 ms for closing.

**Avoid**

- Don't use Transparent Panels or Blur Overview with Blur Cinnamon. They conflict.
- Don't also install the separate Magic Lamp extension. Burn My Windows includes it.
- Use at most one workspace effect. **Desktop Cube Reloaded** is the best maintained, but the built-in slide is closest to Hyprland. Skip Slider and Flipper: their listed versions stop at old Cinnamon releases.
- Blurred app windows only show if the window is see-through. Do this for the terminal only.

## Part 4: Animation settings, hot corners, workspaces

Save as `apply.sh` and run `bash apply.sh`. It skips any key your version doesn't have.

```bash
#!/usr/bin/env bash
# Sets a key only if it exists on this Cinnamon version
put() {
    if gsettings writable "$1" "$2" >/dev/null 2>&1; then
        gsettings set "$1" "$2" "$3" && echo "ok    $2"
    else
        echo "SKIP  $1 $2 (not on this version)"
    fi
}

# Animations
put org.cinnamon desktop-effects true
put org.cinnamon desktop-effects-workspace true
put org.cinnamon desktop-effects-on-menus true
put org.cinnamon desktop-effects-on-dialogs true
put org.cinnamon desktop-effects-change-size true
put org.cinnamon window-effect-speed 1        # 0 to 2

# Window behaviour
put org.cinnamon.muffin edge-tiling true
put org.cinnamon.muffin background-transition "'blend'"
put org.cinnamon.muffin workspace-cycle true
put org.cinnamon.desktop.wm.preferences num-workspaces 5

# Hot corners, as action:enabled:delay in ms
# Order: top left, top right, bottom left, bottom right
# Actions: expo (all workspaces), scale (all windows), desktop, or any command
put org.cinnamon hotcorner-layout "['expo:true:50', 'scale:true:50', 'scale:false:0', 'desktop:true:150']"
put org.cinnamon hotcorner-fullscreen false   # keeps them out of games
```

| Corner | Does |
|---|---|
| Top left | Shows all workspaces |
| Top right | Shows all open windows |
| Bottom left | Off, because the menu is usually there |
| Bottom right | Shows the desktop |

## Part 5: Keyboard shortcuts

These match my Hyprland keys. Several replace Cinnamon defaults:

| Key | Cinnamon default | Becomes |
|---|---|---|
| Super+L | Looking Glass (debug tool) | Lock screen |
| Super+D | Show desktop | Discord (show desktop moves to Super+Shift+D) |
| Super+P | Switch monitor layout | Free for the wallpaper picker (switching moves to Super+Shift+P) |

Before running this, right-click the panel's window list, open **Configure**, and turn off its Super+number shortcuts. Otherwise they clash with switching workspaces.

Save as `keys.sh` and run `bash keys.sh`. Edit the app list at the bottom first.

```bash
#!/usr/bin/env bash
WM=org.cinnamon.desktop.keybindings.wm
MK=org.cinnamon.desktop.keybindings.media-keys
KB=org.cinnamon.desktop.keybindings

# Free the keys that are reused
gsettings set $KB looking-glass-keybinding "[]"
gsettings set $WM show-desktop "['<Super><Shift>d']"
gsettings set $WM switch-monitor "['<Super><Shift>p', 'XF86Display']"

# Windows
gsettings set $WM close "['<Super>q', '<Alt>F4']"
gsettings set $WM toggle-fullscreen "['<Super>f']"
gsettings set $WM toggle-maximized "['<Super><Alt>f', '<Alt>F10']"
gsettings set $WM begin-move "['<Super>z', '<Alt>F7']"
gsettings set $WM begin-resize "['<Super>x', '<Alt>F8']"
gsettings set $WM move-to-center "['<Primary><Super>backslash']"

# Workspaces: Super+number goes there, Super+Alt+number takes the window along
for i in 1 2 3 4 5; do
    gsettings set $WM switch-to-workspace-$i "['<Super>$i']"
    gsettings set $WM move-to-workspace-$i "['<Super><Alt>$i']"
done
gsettings set $WM switch-to-workspace-left  "['<Primary><Super>Left', '<Primary><Alt>Left']"
gsettings set $WM switch-to-workspace-right "['<Primary><Super>Right', '<Primary><Alt>Right']"
gsettings set $WM toggle-workspace-selection "['<Super>Tab', '<Primary><Alt>Up']"

# System
gsettings set $MK screensaver "['<Super>l', '<Primary><Alt>l', 'XF86ScreenSaver']"
gsettings set $MK area-screenshot "['<Super><Shift>s', '<Shift>Print']"

# App shortcuts. Adds to existing custom shortcuts and is safe to run again
app() { # id, name, key, command
    local path="/org/cinnamon/desktop/keybindings/custom-keybindings/$1/"
    local list; list=$(gsettings get $KB custom-list)
    if [[ $list != *"'$1'"* ]]; then
        if [[ $list == "@as []" || $list == "[]" ]]; then list="['$1']"
        else list="${list%]}, '$1']"; fi
        gsettings set $KB custom-list "$list"
    fi
    gsettings set $KB.custom-keybinding:$path name "$2"
    gsettings set $KB.custom-keybinding:$path binding "['$3']"
    gsettings set $KB.custom-keybinding:$path command "$4"
}

app smooth-terminal "Terminal" "<Super>t" "x-terminal-emulator"
app smooth-browser  "Browser"  "<Super>w" "xdg-open https://"
app smooth-editor   "Editor"   "<Super>c" "xed"
app smooth-discord  "Discord"  "<Super>d" "discord"
app smooth-music    "Music"    "<Super>m" "spotify"
```

Already the default, so nothing to do: **Super** opens the menu, **Super+E** opens files, **Super+arrows** snap windows, **Alt+Tab** switches windows.

If a new shortcut doesn't respond, log out and back in.

## Part 6: Launcher and light/dark switch

**Launcher:** try the **Cinnamon App Launcher** extension (`cinnamon-launcher@anaximeno`), a centred, search-first launcher. It lists support for 6.4 to 6.8 but is at an early version (0.1.0). The alternative is the **Cinnamenu** applet, a grid menu. Blur Cinnamon's notes say Cinnamenu's menu may not get blurred.

**Light/dark switch on one key:** save as `~/.local/bin/theme-toggle.sh`, make it executable, and bind it with a line like the ones in Part 5. Check the theme names against `ls /usr/share/themes` first.

```bash
#!/usr/bin/env bash
LIGHT=Mint-Y-Aqua
DARK=Mint-Y-Dark-Aqua
if [[ $(gsettings get org.cinnamon.desktop.interface gtk-theme) == "'$DARK'" ]]; then
    theme=$LIGHT icons=Papirus-Light scheme=prefer-light
else
    theme=$DARK icons=Papirus-Dark scheme=prefer-dark
fi
gsettings set org.cinnamon.desktop.interface gtk-theme "$theme"
gsettings set org.cinnamon.desktop.interface icon-theme "$icons"
gsettings set org.cinnamon.theme name "$theme"
gsettings set org.x.apps.portal color-scheme "$scheme"   # apps that follow the system
```

## Part 7 (optional, experimental): app wheel and wallpaper picker

`reference/` holds my working Hyprland versions. They run on **Quickshell**, which is not in Mint 27's repositories, so it has to be compiled. Do this last, and skip it if Parts 1 to 6 are enough.

**Use:** Mint 27 in the **Cinnamon on Wayland** session (chosen at the login screen). Its window manager includes the layer-shell protocol these overlays need. This is untested on Cinnamon.

**Steps for Claude**

1. Build Quickshell from its official source, following its own BUILD.md. Install to `~/.local`, not system-wide. Mint 27 has Qt 6.10. Rebuild after Qt updates.
2. Get a minimal full-screen overlay working first: transparent, on top, takes the keyboard, closes with Esc. **If that fails, stop and say so.**
3. Port the app wheel:
   - Copy `reference/app-wheel` to `~/.config/app-wheel` and `reference/bin/app-wheel.sh` to `~/.local/bin`.
   - Remove `import Quickshell.Hyprland` and choose the screen another way.
   - Set `terminal` near the top to the installed terminal.
   - Edit `apps.json`. Each entry is a `.desktop` file name without the extension.
   - Light/dark comes from Caelestia's `scheme.json`, which won't exist. Without it the wheel should fall back to dark. Read `org.x.apps.portal color-scheme` instead. The light look had not been checked when this was copied.
   - Bind `~/.local/bin/app-wheel.sh` to Super+A.
4. Port the wallpaper picker:
   - Same Hyprland change as above. Its script needs ImageMagick.
   - Replace `caelestia shell wallpaper list` with a listing of the wallpaper folder.
   - Replace the `caelestia shell wallpaper set` call with `gsettings set org.cinnamon.desktop.background picture-uri "file://..."`.
   - The current wallpaper comes from that same key, not Caelestia's `path.txt`.
   - Bind it to Super+P.
5. Hyprland blurred the area behind both. Cinnamon probably won't, so raise `backdropDim` to about 0.65.
6. Always close the wheel before restarting Quickshell. Quitting it while open crashed it once here.

Expect each to use roughly 130 to 140 MB of RAM once opened.

If Quickshell doesn't work out, a full-screen **rofi** grid with icons (`sudo apt install rofi`) is a simple replacement without the wheel or its animations.

---

## If something goes wrong

| Problem | Fix |
|---|---|
| Panel or menus look broken | `Ctrl+Alt+Esc` restarts Cinnamon (on X11). On Wayland, log out and back in |
| An extension misbehaves | Turn it off in System Settings > Extensions |
| Can't reach the settings | `Ctrl+Alt+F3`, log in, run `dbus-run-session gsettings set org.cinnamon enabled-extensions "[]"`, then reboot |
| Laggy or hot | Turn off blur for windows first, then Burn My Windows, then Rounded Corners |
| Video memory keeps growing | Known with Rounded Corners before Cinnamon 6.8. Turn it off or upgrade |

**Undo everything** (returns all Cinnamon settings to the Part 1 backup):

```bash
[ -s ~/cinnamon-backup/cinnamon.dconf ] && dconf reset -f /org/cinnamon/ && dconf load /org/cinnamon/ < ~/cinnamon-backup/cinnamon.dconf
```

Then log out and back in.

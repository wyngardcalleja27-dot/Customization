#!/usr/bin/env bash
# Slanted wallpaper carousel (Quickshell).
#   wp-picker.sh          open / close the picker
#   wp-picker.sh --list   print "<thumb>\t<wallpaper>" lines, building missing thumbs
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wp-picker"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/wp-picker"

make_thumb() { # $1 = wallpaper, $2 = thumb. Written atomically so a kill can't leave a broken one
    local tmp="$2.$$.jpg"
    if magick -define jpeg:size=2560x1440 "$1[0]" -auto-orient -resize '1280x720^' \
        -gravity center -extent 1280x720 -strip -quality 90 "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$2"
    else
        rm -f "$tmp"
    fi
}

if [[ $1 == --thumb ]]; then
    make_thumb "$2" "$3"
elif [[ $1 == --list ]]; then
    mkdir -p "$CACHE"
    walls=() thumbs=() jobs=()
    while IFS= read -r img; do
        [[ -f $img ]] || continue
        # Keyed on path + mtime + size: same-named files never collide, edited ones refresh
        key=$(printf '%s' "$img:$(stat -Lc '%Y:%s' -- "$img")" | md5sum)
        thumb="$CACHE/${key%% *}.jpg"
        walls+=("$img") thumbs+=("$thumb")
        [[ -s $thumb ]] || jobs+=("$img" "$thumb")
    done < <(caelestia shell wallpaper list)

    ((${#jobs[@]})) && printf '%s\0' "${jobs[@]}" | xargs -0 -n2 -P"$(nproc)" "$0" --thumb

    for i in "${!walls[@]}"; do
        [[ -s ${thumbs[i]} ]] && printf '%s\t%s\n' "${thumbs[i]}" "${walls[i]}"
    done
    exit 0
else
    # Already running: toggle it. Otherwise start it (it opens itself on launch).
    qs -p "$CONF" ipc call picker toggle >/dev/null 2>&1 || exec qs -p "$CONF" -n -d
fi

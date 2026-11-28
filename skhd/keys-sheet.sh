#!/opt/homebrew/bin/bash
# THE KEYS SHEET'S TEXT: what keys-panel.js draws, read from the configs at the press.
#
#   keys-sheet.sh            prints the sheet, one record per line
#
# NOTHING HERE IS A LIST OF KEYS. The chords come from skhdrc (and the local file it
# .loads, skhd_lines below), the mouse from
# yabairc, and the space switching from macOS's own preferences, every time the
# panel opens. So an edit to skhdrc is on the sheet at the next press, and the sheet
# cannot describe a binding that no longer exists.
#
# What IS here is the English for each yabai command. A binding whose command this
# table does not know still appears, with "? " and the command itself as its
# description: missing from the sheet is the failure this file exists to prevent.
# Preflight 4c fails on any "? " row, so the table is kept up with skhdrc.
#
# Records, '|' separated, because no chord or description contains one:
#   S|section title                skhdrc's "# --- title ---" headers
#   K|mods|keys|description        mods and keys already as glyphs

SKHD_DIR="${BASH_SOURCE[0]%/*}"
SKHDRC="${KEYS_SKHDRC:-$SKHD_DIR/skhdrc}"
YABAIRC="${KEYS_YABAIRC:-$SKHD_DIR/../yabai/yabairc}"
HOTKEYS="${KEYS_HOTKEYS:-$HOME/Library/Preferences/com.apple.symbolichotkeys.plist}"

# The glyphs macOS prints in its own menus, in the order it prints them.
mods_glyphs() {
    local m out=""
    for m in ctrl alt shift cmd; do
        case " ${1//+/ } " in
            *" $m "*) case "$m" in
                          ctrl) out+="⌃" ;; alt) out+="⌥" ;;
                          shift) out+="⇧" ;; cmd) out+="⌘" ;;
                      esac ;;
        esac
    done
    printf '%s' "$out"
}

# skhd's keycodes for keys it has no literal for. Anything else prints as itself.
key_glyph() {
    case "$1" in
        0x21) printf '[' ;; 0x1E) printf ']' ;; 0x18) printf '=' ;;
        0x2C) printf '/' ;; 0x2B) printf ',' ;; 0x2F) printf '.' ;;
        space) printf 'Space' ;; return) printf '↩' ;;
        *) printf '%s' "$1" ;;
    esac
}

# describe <command> -> the English. The first yabai call on the line is the one
# that names the action; the rest (a focus after a move, the bar's trigger) follow it.
describe() {
    local c="$1" y
    y="${c%%;*}"
    case "$y" in
        *"window --close"*)          printf 'close window' ;;
        *"window --focus "*"space --focus "*) printf 'focus window, else space' ;;
        *"window --focus "*)         printf 'focus window' ;;
        *"window --swap "*)          printf 'swap with neighbour' ;;
        *"window --warp "*)          printf 'warp (re-split there)' ;;
        *"--ratio rel:-"*)           printf 'shrink this split' ;;
        *"--ratio rel:"*)            printf 'grow this split' ;;
        *"space --balance"*)         printf 'even out the space' ;;
        *"--toggle zoom-fullscreen"*) printf 'fill the space / back' ;;
        *"--toggle float"*)          printf 'float centred / back' ;;
        *"--toggle split"*)          printf 'side-by-side ⇄ stacked' ;;
        *"space --rotate"*)          printf 'rotate layout 90°' ;;
        *"window --space "*)         printf 'send window to space, follow' ;;
        *"to-space.sh "*)            printf 'send window to space, follow' ;;
        *"warp-or-space.sh "*)       printf 'warp, else carry to next space' ;;
        *"gaps.sh"*)                 printf 'gaps large ⇄ small' ;;
        *"--restart-service"*)       printf 'restart yabai' ;;
        *"keys.sh"*)                 printf 'this sheet' ;;
        *"plain-window.sh"*)         printf 'new plain terminal' ;;
        *"btop-window.sh"*)         printf 'btop' ;;
        *"/usr/bin/open -a "*)       y="${y#*open -a }"; y="${y//\"/}"; printf '%s' "$y" ;;
        *)                           printf "? %s" "${c#/opt/homebrew/bin/}" ;;
    esac
}

# skhd_lines <file> [depth] -> the file's lines, each `.load "<file>"` replaced by that
# file's, in place: that is how skhdrc brings in this Mac's own app keys (local.skhdrc,
# gitignored), and in place keeps them in the section the .load sits in. Resolved as
# skhd 0.3.9 does (parse.c): a path not starting with / is relative to the directory
# of the file that names it. Unreadable is skipped, as skhd only warns. The depth
# bound is ours; skhd has none, and a file that loads itself would never finish here.
skhd_lines() {
    local file="$1" depth="${2:-0}" line target dir=.
    [[ "$file" == */* ]] && dir="${file%/*}"
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ "$line" =~ ^[[:space:]]*\.load[[:space:]]+\"([^\"]*)\" ]]; then
            target="${BASH_REMATCH[1]}"
            [[ "$target" == /* ]] || target="$dir/$target"
            [ "$depth" -lt 4 ] && [ -r "$target" ] && skhd_lines "$target" $((depth + 1))
            continue
        fi
        printf '%s\n' "$line"
    done < "$file"
}

# Rows with the same modifiers and description become one row, keys side by side:
# the four focus chords are "⌥⇧ h j k l", not four lines. In skhdrc's order.
emit_skhd() {
    local line lhs cmd mods key desc id
    local -a order=()
    local -A keys=()
    while IFS= read -r line; do
        case "$line" in
            "# ---"*)
                flush_skhd
                line="${line#\# --- }"; line="${line%% ---*}"; line="${line%%:*}"
                printf 'S|%s\n' "$line"
                continue ;;
            \#*|"") continue ;;
        esac
        [[ "$line" == *" : "* ]] || continue
        lhs="${line%% : *}"; cmd="${line#* : }"
        if [[ "$lhs" == *" - "* ]]; then
            mods="${lhs%% - *}"; key="${lhs##* - }"
        else
            mods=""; key="$lhs"
        fi
        mods="${mods// /}"; key="${key// /}"
        desc=$(describe "$cmd")
        id="$(mods_glyphs "$mods")|$desc"
        if [ -z "${keys[$id]+set}" ]; then order+=("$id"); keys[$id]=""; fi
        keys[$id]+="${keys[$id]:+ }$(key_glyph "$key")"
    done < <(skhd_lines "$SKHDRC")
    flush_skhd
}

# Prints the rows gathered since the last section header, and forgets them. Reads
# and clears emit_skhd's locals, which bash's dynamic scope hands down.
flush_skhd() {
    local id
    for id in "${order[@]}"; do
        printf 'K|%s|%s|%s\n' "${id%%|*}" "${keys[$id]}" "${id#*|}"
    done
    order=(); keys=()
}

# yabai's mouse chords, from the one line that names the modifier.
emit_mouse() {
    local mm
    mm=$(grep -E '^[^#]*config[[:space:]]+mouse_modifier' "$YABAIRC" 2>/dev/null | awk '{print $NF}')
    [ -n "$mm" ] || return 0
    mm=$(mods_glyphs "$mm")
    printf 'S|mouse\n'
    printf 'K|%s|drag|move window\n' "$mm"
    printf 'K|%s|right-drag|resize window\n' "$mm"
    printf 'K|%s|drag onto a window|swap the two\n' "$mm"
}

# macOS's "Switch to Desktop N": hotkey ids 118 onward, Ctrl-N by default. Counts the
# run of enabled ones from 1, which is the run a hand can use without looking.
emit_spaces() {
    local i n=0 on
    for i in 118 119 120 121 122 123 124 125 126; do
        on=$(gtimeout 2 /usr/bin/plutil -extract "AppleSymbolicHotKeys.$i.enabled" raw -o - "$HOTKEYS" 2>/dev/null)
        [ "$on" = true ] || break
        n=$((n + 1))
    done
    [ "$n" -gt 0 ] || return 0
    printf 'S|macOS\n'
    if [ "$n" -eq 1 ]; then printf 'K|⌃|1|go to space 1\n'
    else printf 'K|⌃|1 … %s|go to space N\n' "$n"; fi
}

emit_skhd
emit_spaces
emit_mouse

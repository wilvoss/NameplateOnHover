#!/bin/bash
# Nameplates on Hover - tester kit installer (Mac). In Terminal:  bash install-mac.sh
# It copies the add-on in this kit into your AddOns folder, replacing any older version, then
# deletes the kit's own files. It downloads nothing and leaves nothing running.
set -u

NAME="NameplatesOnHover"

fail() {
    echo
    echo "Not installed: $1"
    echo "The kit is still here, so you can try again."
    exit 1
}

version_of() { sed -n 's/^## Version:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$1/$NAME.toc" 2>/dev/null | head -n 1; }

# The AddOns folder for a path someone gave: AddOns itself, _forever_, or the game's folder.
resolve_addons() {
    local path="${1%/}"
    [ -n "$path" ] && [ -d "$path" ] || return 0
    case "$(basename "$path")" in
        AddOns) echo "$path" ;;
        _forever_) echo "$path/Interface/AddOns" ;;
        *) if [ -d "$path/_forever_" ]; then echo "$path/_forever_/Interface/AddOns"; fi ;;
    esac
}

# Dragging a folder into Terminal escapes spaces with backslashes and may add a trailing space.
unescape() { printf '%s' "$1" | sed 's/\\\(.\)/\1/g; s/[[:space:]]*$//'; }

main() {
    local kit source version target="" place answer installed before
    kit="$(cd "$(dirname "$0")" && pwd)"
    source="$kit/$NAME"
    grep -q '^ns\.CHANNEL = "tester"' "$source/Channel.lua" 2>/dev/null \
        || fail "The add-on is missing from this kit. Unzip the whole kit and try again."
    version="$(version_of "$source")"
    echo
    echo "Nameplates on Hover $version - tester kit"
    echo

    # Where the game is: the usual places, else ask.
    for place in \
        "/Applications/World of Warcraft" \
        "$HOME/Applications/World of Warcraft" \
        "/Users/Shared/World of Warcraft"; do
        target="$(resolve_addons "$place")"
        if [ -n "$target" ]; then break; fi
    done
    if [ -n "$target" ]; then
        echo "It will be installed here: $target"
        read -r -p "Press Return to continue, or drag a different World of Warcraft folder here and press Return: " answer
        if [ -n "$answer" ]; then target="$(resolve_addons "$(unescape "$answer")")"; fi
    fi
    while [ -z "$target" ]; do
        read -r -p "Drag your World of Warcraft folder (the one with _forever_ in it) here and press Return: " answer \
            || fail "No World of Warcraft folder was given."
        target="$(resolve_addons "$(unescape "$answer")")"
        if [ -z "$target" ]; then echo "There's no _forever_ folder there."; fi
    done
    mkdir -p "$target" || fail "Couldn't make the AddOns folder."
    installed="$target/$NAME"
    if [ "$source" -ef "$installed" ]; then
        fail "This kit was unzipped straight into your AddOns folder. Unzip it somewhere else and try again."
    fi

    # Copy next to the add-on, then swap by renaming, putting the old version back if that fails.
    before="$(version_of "$installed")"
    rm -rf "$installed.noh-new" "$installed.noh-old"
    cp -R "$source" "$installed.noh-new" || fail "Couldn't copy into the AddOns folder."
    if [ -d "$installed" ]; then
        mv "$installed" "$installed.noh-old" || fail "Couldn't move the old version aside."
    fi
    if ! mv "$installed.noh-new" "$installed"; then
        if [ -d "$installed.noh-old" ]; then mv "$installed.noh-old" "$installed"; fi
        fail "Couldn't put the new version in place."
    fi
    rm -rf "$installed.noh-old"
    echo "Installed $version${before:+ (replaced $before)}."

    # Delete the kit: only the files it came with, then its folder if nothing else is in there.
    cd "$HOME" || cd /
    rm -rf "$source"
    rm -f "$kit/Install on Windows.cmd" "$kit/install-windows.ps1" "$kit/install-mac.sh" "$kit/NOH README.txt"
    rmdir "$kit" 2>/dev/null
    if [ -e "$source" ] || [ -e "$kit/install-mac.sh" ]; then
        echo "Couldn't delete all of the kit. You can delete this folder yourself: $kit"
    else
        echo "This kit has deleted itself. Nothing is left running."
    fi
    echo
    echo "If World of Warcraft is running, quit it completely and start it again. Typing /reload isn't enough."
    exit 0
}

main

#!/bin/bash
# Nameplates on Hover - tester updater (Mac).
# launchd runs this every hour (com.nameplatesonhover.updater). It is safe to run by hand.
# It asks the NOH update server for the newest tester build and, if it is newer than the one in
# your AddOns folder, swaps it in. The game picks it up on your next /reload or login.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="$HERE/updater.log"
AGENT="NOH-Updater/1 (Mac)"

log() {
    local line
    line="$(date '+%Y-%m-%d %H:%M:%S')  $*"
    echo "$line" >> "$LOG"
    if [ -t 1 ]; then echo "$line"; fi
}
conf() { sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$HERE/config.txt" | head -n 1 | tr -d '\r'; }

# Keep the log short.
if [ -f "$LOG" ] && [ "$(wc -l < "$LOG")" -gt 500 ]; then
    tail -n 400 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

URL="$(conf url)"
KEY="$(conf key)"
ADDONS="$(conf addons)"
ADDON="$ADDONS/NameplatesOnHover"

# The build in the AddOns folder, from its Channel.lua (0 if it isn't a tester build).
INSTALLED="$(sed -n 's/^ns\.BUILD = \([0-9][0-9]*\).*/\1/p' "$ADDON/Channel.lua" 2>/dev/null | head -n 1)"
INSTALLED="${INSTALLED:-0}"
LATEST="nil"

lua_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\r\n' '  '; }

# What the Testers box on the settings page shows (read by the game on login or /reload).
write_status() {
    [ -f "$ADDON/NameplatesOnHover.toc" ] || return 0
    printf 'local _, ns = ...\n-- Written by the NOH tester updater. The game reads it on login or /reload.\nns.UPDATER = { checked = %s, installed = %s, latest = %s, result = "%s" }\n' \
        "$(date +%s)" "$INSTALLED" "$LATEST" "$(lua_escape "$1")" > "$ADDON/UpdaterStatus.lua"
}

fail() {
    log "Check failed: $1"
    write_status "Check failed: $1"
    exit 1
}

[ -n "$URL" ] && [ -n "$KEY" ] && [ -n "$ADDONS" ] || fail "config.txt is missing its url, key or addons"

WORK="$(mktemp -d -t noh-update)" || fail "couldn't make a temporary folder"
trap 'rm -rf "$WORK"' EXIT

CODE="$(curl -sS -o "$WORK/latest.txt" -w '%{http_code}' -H "X-NOH-Key: $KEY" -A "$AGENT" --max-time 30 "$URL/latest.txt")" \
    || fail "couldn't reach the update server"
[ "$CODE" = "401" ] && fail "your tester key was not accepted"
[ "$CODE" = "200" ] || fail "the update server answered $CODE"

field() { sed -n "s/^$1=//p" "$WORK/latest.txt" | head -n 1 | tr -d '\r'; }
BUILD="$(field build)"
VERSION="$(field version)"
FILE="$(field file)"
SHA="$(field sha256)"
case "$BUILD" in ''|*[!0-9]*) fail "the update server sent something unexpected" ;; esac
LATEST="$BUILD"

if [ "$BUILD" -le "$INSTALLED" ] && [ -f "$ADDON/NameplatesOnHover.toc" ]; then
    write_status "Up to date"
    log "Up to date (build $INSTALLED)"
    exit 0
fi
[ -d "$ADDONS" ] || fail "AddOns folder not found: $ADDONS"

curl -fsS -o "$WORK/build.zip" -H "X-NOH-Key: $KEY" -A "$AGENT" --max-time 120 "$URL/$FILE" \
    || fail "the download failed"
GOT="$(shasum -a 256 "$WORK/build.zip" | cut -d ' ' -f 1)"
[ "$GOT" = "$SHA" ] || fail "the download was damaged (checksum mismatch)"
unzip -q "$WORK/build.zip" -d "$WORK/unpacked" || fail "couldn't unpack the download"
[ -f "$WORK/unpacked/NameplatesOnHover/NameplatesOnHover.toc" ] || fail "the download has no NameplatesOnHover folder"

# Copy next to the add-on first, then swap by renaming, putting the old version back if the swap fails.
rm -rf "$ADDON.noh-new" "$ADDON.noh-old"
cp -R "$WORK/unpacked/NameplatesOnHover" "$ADDON.noh-new" || fail "couldn't copy into the AddOns folder"
if [ -d "$ADDON" ]; then
    mv "$ADDON" "$ADDON.noh-old" || fail "couldn't move the old version aside"
fi
if ! mv "$ADDON.noh-new" "$ADDON"; then
    [ -d "$ADDON.noh-old" ] && mv "$ADDON.noh-old" "$ADDON"
    fail "couldn't put the new version in place"
fi
rm -rf "$ADDON.noh-old"

INSTALLED="$BUILD"
write_status "Updated to v$VERSION"
log "Updated to v$VERSION (build $BUILD). Type /reload in game to load it."

#!/bin/bash
# Nameplates on Hover - tester updater setup (Mac).
# In Terminal:  bash install-mac.sh             (install, or reinstall)
#               bash install-mac.sh --uninstall
# Installs the updater for your Mac user only: no administrator password needed.
set -eu

KIT="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/Library/Application Support/NOH-Updater"
LABEL="com.nameplatesonhover.updater"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

echo
echo "Nameplates on Hover - tester updater"
echo "------------------------------------"

if [ "${1:-}" = "--uninstall" ]; then
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    rm -rf "$DEST"
    echo "The updater is removed. The add-on itself is still in your AddOns folder:"
    echo "delete the NameplatesOnHover folder there if you want it gone too."
    exit 0
fi

conf() { sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$1" 2>/dev/null | head -n 1 | tr -d '\r'; }
URL="$(conf "$KIT/config.txt" url)"
KEY="$(conf "$KIT/config.txt" key)"
NAME="$(conf "$KIT/config.txt" name)"
if [ -z "$URL" ] || [ -z "$KEY" ]; then
    echo "config.txt in this kit is missing its url or key."
    exit 1
fi

# Find the game's AddOns folder: the one from an earlier install, else the usual places, else ask.
ADDONS=""
for candidate in \
    "$(conf "$DEST/config.txt" addons)" \
    "/Applications/World of Warcraft/_forever_/Interface/AddOns" \
    "$HOME/Applications/World of Warcraft/_forever_/Interface/AddOns" \
    "/Users/Shared/World of Warcraft/_forever_/Interface/AddOns"; do
    if [ -n "$candidate" ] && [ -d "$candidate" ]; then ADDONS="$candidate"; break; fi
done
if [ -n "$ADDONS" ]; then
    echo "Found your AddOns folder: $ADDONS"
    read -r -p "Press Return to use it, or drag a different AddOns folder here and press Return: " ANSWER
    if [ -n "$ANSWER" ]; then ADDONS="$ANSWER"; fi
fi
while [ -z "$ADDONS" ] || [ ! -d "${ADDONS%/}" ]; do
    if [ -n "$ADDONS" ]; then echo "Can't find $ADDONS"; fi
    read -r -p "Drag your World of Warcraft/_forever_/Interface/AddOns folder here and press Return: " ADDONS
    # Dragging into Terminal escapes spaces with backslashes and may add a trailing space.
    ADDONS="$(printf '%s' "$ADDONS" | sed 's/\\ / /g; s/[[:space:]]*$//')"
done
ADDONS="${ADDONS%/}"

# The updater and its settings, in your user's Application Support folder.
mkdir -p "$DEST"
cp "$KIT/noh-updater.sh" "$DEST/noh-updater.sh"
chmod +x "$DEST/noh-updater.sh"
{
    echo "# NOH tester updater settings. The key is yours alone: please do not share it."
    echo "name=$NAME"
    echo "url=$URL"
    echo "key=$KEY"
    echo "addons=$ADDONS"
} > "$DEST/config.txt"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

# At login and every hour.
xml_escape() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$(xml_escape "$DEST/noh-updater.sh")</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>StartInterval</key>
    <integer>3600</integer>
    <key>StandardErrorPath</key>
    <string>$(xml_escape "$DEST/launchd-errors.log")</string>
</dict>
</plist>
EOF
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Installed. It checks for a new build at login and every hour."
echo
echo "Checking now..."
/bin/bash "$DEST/noh-updater.sh" || true
echo
echo "Done. If World of Warcraft is running, type /reload to load the new build."

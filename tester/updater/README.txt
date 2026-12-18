Nameplates on Hover - tester kit
================================

Thank you for testing Nameplates on Hover (NOH)! This kit installs a small updater that keeps
the tester build of NOH up to date for you. It checks for a new build every hour and puts it in
your AddOns folder. A new build takes effect the next time you type /reload or log in.

The tester build has a Testers box at the bottom of its settings page (/noh). It shows which
build you have and what the updater last did, and has a button for reporting a problem.

Before you start: if you installed NOH from CurseForge, remove it there first. Otherwise the
CurseForge app and this updater keep replacing each other's copy.


WINDOWS
-------
1. Unzip this kit anywhere (right-click the zip, Extract All).
2. Double-click "Install on Windows.cmd".
   If Windows says it protected your PC, click "More info", then "Run anyway".
3. It finds your AddOns folder (or asks for it), installs the updater, and gets the latest build.

To remove it, double-click "Uninstall on Windows.cmd".
The updater lives in %LOCALAPPDATA%\NOH-Updater, with a log in updater.log.


MAC
---
1. Unzip this kit (double-click the zip).
2. Open Terminal (Applications > Utilities > Terminal).
3. Type  bash  and a space, drag install-mac.sh from the kit into the Terminal window, and press
   Return.
4. It finds your AddOns folder (or asks you to drag it in), installs the updater, and gets the
   latest build.

To remove it, do the same with:  bash install-mac.sh --uninstall
The updater lives in ~/Library/Application Support/NOH-Updater, with a log in updater.log.
If your World of Warcraft folder is inside Documents, Desktop or Downloads, macOS may block the
updater from writing there. Keeping the game in Applications avoids that.


REPORTING A PROBLEM
-------------------
In game, open /noh, scroll to the Testers box and click Report a Problem. The window that opens
says what to do: copy the report, write an email saying what went wrong (and the steps that make
it happen, if you can), paste the report under it, and send it to the person who gave you this kit.

Sometimes I may ask you to type a command first, such as /noh dumpplate. Do that, then click
Report a Problem as usual: the report includes what the command recorded.


Your key is in config.txt. It's yours alone, so please don't share the kit.

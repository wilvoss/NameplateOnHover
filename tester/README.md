# NOH builds and tester kits

This folder builds the add-on's zips. Players never see it: the CurseForge zip holds only the
`NameplatesOnHover` folder and `LICENSE.md`.

## How it fits together

- **Channels.** `NameplatesOnHover/Channel.lua` says which build the add-on is: `dev` (the source
  folder), `tester` (the kits) or `release` (CurseForge). The scripts write their own copy into each
  zip. Dev and tester builds show a Testers box on the settings page.
- **Tester kits.** `NOH-Tester-Kit-<version>.zip` holds the add-on itself and one-time installers for
  Windows and Mac (`installer/`). The installer replaces the add-on in the tester's AddOns folder,
  then deletes the kit's own files. It downloads nothing and leaves nothing running.
  A new version means a new kit, run the same way.

## Commands

Run `npm install` here once (needs Node.js LTS).

| Command | What it does |
|---|---|
| `npm run kit` | Checks the Lua and makes the kit for the version in the .toc, from the add-on folder as it is now. Then opens File Explorer with it selected. |
| `npm run kit:open` | Opens File Explorer with this version's kit selected. |
| `npm run kit:version` | The add-on's version, and whether its kit is up to date. |
| `npm run dev` | Installs the add-on folder as it is now in your own game (`scripts/dev.mjs` has the path). |
| `npm run check` | Parses every .lua file as Lua 5.1. Building does this too. |
| `npm run build:release` | `dist/NameplatesOnHover-<version>.zip` for CurseForge. |

Shortcuts in the user's PowerShell profile (`Documents\WindowsPowerShell\profile.ps1`) run the first
four from any folder: `testkit`, `testkit open`, `testkit version` and `testkit dev`.

## Not committed

`dist/` (zips and kits), `node_modules/`.

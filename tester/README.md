# NOH builds and the tester channel

This folder builds the add-on's zips and runs the auto-updating tester channel. Players never see
it: the CurseForge zip holds only the `NameplatesOnHover` folder and `LICENSE.md`.

## How it fits together

- **Channels.** `NameplatesOnHover/Channel.lua` says which build the add-on is: `dev` (the source
  folder), `tester` or `release` (CurseForge). The build script writes its own copy into each zip.
  Dev and tester builds show a Testers box on the settings page. It has build and updater status,
  Report a Problem, the diagnostics, and experimental features (`ns.EXPERIMENTS` in Core.lua).
- **Update server.** A Cloudflare Worker (`worker/index.js`, deployed as `noh-updates`) serves the
  R2 bucket `noh-tester-builds` to requests carrying a valid tester key (`X-NOH-Key` header). The
  bucket keeps every build. `latest.json` and `latest.txt` point at the newest one.
- **Updaters.** `updater/` holds a PowerShell updater (an hourly scheduled task, run headless) and
  a bash one (a launchd agent, at login and hourly). Each compares the newest build with
  `ns.BUILD` in the installed `Channel.lua` and swaps the folder if it's newer. It then writes
  `UpdaterStatus.lua`, which the Testers box shows after a `/reload`.
- **Tester kits.** One zip per tester, with both updaters and a `config.txt` holding their key.

## Setup on a new computer

1. Install Node.js LTS, then run `npm install` in this folder.
2. Set the Cloudflare token as a user environment variable named `CLOUDFLARE_API_TOKEN`. It needs
   Workers Scripts Edit and R2 Edit.
3. Copy `local.example.json` to `local.json` and fill in the account ID and the Worker address. It
   isn't committed, because the repo is public and shouldn't name the account.
4. Copy `testers.json` from the old computer. It's the only record of the tester keys, since the
   Worker's copy can't be read back. Without it, adding a tester replaces everyone's keys.

## Commands

| Command | What it does |
|---|---|
| `npm run check` | Parses every .lua file as Lua 5.1. Building does this too. |
| `npm run build:release` | `dist/NameplatesOnHover-<version>.zip` for CurseForge. |
| `npm run publish:tester` | Builds a tester build from the add-on folder as it is now and uploads it. Testers get it within the hour. |
| `npm run tester:add -- "Name"` | Makes a key and pushes it to the Worker. Writes `dist/kits/NOH-Tester-Kit-Name.zip` to send them. |
| `npm run tester:remove -- "Name"` | Their key stops working at once. |
| `npm run tester:list` / `tester:kit -- "Name"` | Lists testers, or remakes a kit. |
| `npm run deploy:worker` | Redeploys the Worker after changing `worker/index.js` or `wrangler.jsonc`. |
| `npm run logs` | Live log of who fetches what. |

## Not committed

`local.json` (account), `testers.json` (keys), `dist/` (zips and kits), `node_modules/`.

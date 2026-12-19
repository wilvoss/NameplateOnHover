// testkit dev (npm run dev): puts the add-on folder as it is now into your own game, replacing
// whatever is installed there (a tester kit's build, say). Your NOH settings aren't touched.
// The game's AddOns folder: NOH_ADDONS if it's set, else the one below.
import fs from "node:fs";
import path from "node:path";
import { ADDON, ADDON_DIR, checkLua, readVersion } from "./lib.mjs";

const ADDONS = process.env.NOH_ADDONS || "C:\\World of Warcraft\\_forever_\\Interface\\AddOns";

export function installDev() {
  checkLua();
  if (!fs.existsSync(ADDONS)) throw new Error(`AddOns folder not found: ${ADDONS}`);
  const target = path.join(ADDONS, ADDON);
  const staged = `${target}.noh-new`;
  const aside = `${target}.noh-old`;
  // Copy next to the add-on, then swap by renaming, putting the old version back if that fails.
  for (const dir of [staged, aside]) fs.rmSync(dir, { recursive: true, force: true });
  fs.cpSync(ADDON_DIR, staged, { recursive: true });
  if (fs.existsSync(target)) fs.renameSync(target, aside);
  try {
    fs.renameSync(staged, target);
  } catch (error) {
    if (fs.existsSync(aside)) fs.renameSync(aside, target);
    throw error;
  }
  fs.rmSync(aside, { recursive: true, force: true });
  console.log(`Installed your dev version (${readVersion()}) in ${target}\nType /reload in game.`);
}

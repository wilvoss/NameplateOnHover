// node scripts/build.mjs check     parse every .lua file; nothing is written
// node scripts/build.mjs release   dist/NameplatesOnHover-<version>.zip, for CurseForge
// Tester kits: see kit.mjs.
import path from "node:path";
import { pathToFileURL } from "node:url";
import { ADDON, DIST, addonEntries, checkLua, readVersion, writeFile, zipFolder } from "./lib.mjs";

export function buildRelease() {
  checkLua();
  const version = readVersion();
  const zip = zipFolder(addonEntries("release"));
  const file = path.join(DIST, `${ADDON}-${version}.zip`);
  writeFile(file, zip);
  return { file, version, size: zip.length };
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const mode = process.argv[2] || "check";
  try {
    if (mode === "check") {
      checkLua();
      console.log("Lua OK.");
    } else if (mode === "release") {
      const { file, size } = buildRelease();
      console.log(`Release zip: ${file} (${size} bytes)`);
    } else {
      throw new Error(`Unknown mode "${mode}": use check or release.`);
    }
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}

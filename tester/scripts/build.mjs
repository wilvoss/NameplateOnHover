// node scripts/build.mjs check     parse every .lua file; nothing is written
// node scripts/build.mjs release   dist/NameplatesOnHover-<version>.zip, for CurseForge
// node scripts/build.mjs tester    dist/tester/: a tester build zip plus latest.json / latest.txt
import path from "node:path";
import fs from "node:fs";
import { pathToFileURL } from "node:url";
import { ADDON, DIST, buildNumber, buildZip, checkLua, gitCommit, readVersion, sha256, writeFile } from "./lib.mjs";

export function buildTester() {
  checkLua();
  const version = readVersion();
  const build = buildNumber();
  const zip = buildZip("tester", build);
  const file = `builds/${ADDON}-${version}-b${build}.zip`;
  const { commit, dirty } = gitCommit();
  const manifest = {
    version,
    build,
    file,
    sha256: sha256(zip),
    size: zip.length,
    published: new Date().toISOString(),
    commit: dirty ? `${commit}+uncommitted` : commit,
  };
  const out = path.join(DIST, "tester");
  fs.rmSync(out, { recursive: true, force: true });
  writeFile(path.join(out, file), zip);
  writeFile(path.join(out, "latest.json"), JSON.stringify(manifest, null, 2) + "\n");
  writeFile(path.join(out, "latest.txt"),
    Object.entries(manifest).map(([k, v]) => `${k}=${v}`).join("\n") + "\n");
  return { out, manifest, dirty };
}

export function buildRelease() {
  checkLua();
  const version = readVersion();
  const zip = buildZip("release");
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
    } else if (mode === "tester") {
      const { out, manifest } = buildTester();
      console.log(`Tester build ${manifest.build} (v${manifest.version}) in ${out}`);
    } else {
      throw new Error(`Unknown mode "${mode}": use check, release or tester.`);
    }
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}

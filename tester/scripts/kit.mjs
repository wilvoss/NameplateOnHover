// testkit          (npm run kit)          dist/kits/NOH-Tester-Kit-<version>.zip: the add-on as it
//                                         is now, with one-time installers for Windows and Mac
// testkit version  (npm run kit:version)  the add-on's version, and whether its kit is up to date
// testkit dev      (npm run dev)          installs your dev version in your own game (dev.mjs)
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { unzipSync } from "fflate";
import { ADDON, DIST, TESTER_DIR, addonEntries, buildNumber, checkLua, readVersion, writeFile, zipFolder } from "./lib.mjs";
import { installDev } from "./dev.mjs";

const INSTALLER_DIR = path.join(TESTER_DIR, "installer");
const INSTALLERS = ["NOH README.txt", "Install on Windows.cmd", "install-windows.ps1", "install-mac.sh"];

const version = readVersion();
const kitFile = path.join(DIST, "kits", `NOH-Tester-Kit-${version}.zip`);

// Windows wants CRLF in .cmd files; bash wants LF. Git may have changed either on checkout.
function installer(name) {
  const text = fs.readFileSync(path.join(INSTALLER_DIR, name), "utf8").replace(/\r\n/g, "\n").replaceAll("{VERSION}", version);
  return Buffer.from(name.endsWith(".sh") ? text : text.replace(/\n/g, "\r\n"), "utf8");
}

function kitEntries() {
  const entries = {};
  for (const name of INSTALLERS) entries[name] = installer(name);
  return Object.assign(entries, addonEntries("tester", buildNumber()));
}

// Whether the kit already made for this version holds the same files as now. Channel.lua is left
// out: it carries the build time.
function kitMatches(entries) {
  const old = unzipSync(new Uint8Array(fs.readFileSync(kitFile)));
  const names = (files) => Object.keys(files).filter((name) => name !== `${ADDON}/Channel.lua`).sort();
  return names(old).join("\n") === names(entries).join("\n")
    && names(entries).every((name) => Buffer.from(old[name]).equals(entries[name]));
}

// The zip's name in bold cyan, then its folder as a clickable link (Ctrl+click in VS Code's
// terminal). Plain text when the output isn't a terminal.
function describeKit() {
  const zip = path.basename(kitFile);
  const folder = path.dirname(kitFile);
  if (!process.stdout.isTTY) return `  ${zip}\n  in ${folder}`;
  const link = `\x1b]8;;${pathToFileURL(folder).href}\x1b\\${folder}\x1b]8;;\x1b\\`;
  return `  \x1b[1;96m${zip}\x1b[0m\n  in ${link}`;
}

try {
  const command = process.argv.slice(2).join(" ").trim();
  const exists = fs.existsSync(kitFile);
  if (command === "") {
    checkLua();
    const entries = kitEntries();
    const changed = exists && !kitMatches(entries);
    writeFile(kitFile, zipFolder(entries));
    console.log(`Made the ${version} kit. Send testers this file:\n${describeKit()}`);
    if (changed) {
      console.log(`\nNote: this replaced an earlier ${version} kit with different contents. If you already sent that`
        + `\none, change "## Version:" in ${ADDON}.toc and run testkit again, so testers can tell them apart.`);
    }
  } else if (command === "version") {
    console.log(`Add-on version: ${version}`);
    if (!exists) console.log("No kit for this version yet: testkit makes one.");
    else if (kitMatches(kitEntries())) console.log(`Its kit is up to date:\n${describeKit()}`);
    else console.log(`Its kit is out of date (the add-on or installer has changed since):\n${describeKit()}`);
  } else if (command === "dev") {
    installDev();
  } else {
    throw new Error("Use testkit (make the kit), testkit version, or testkit dev (install your dev version).");
  }
} catch (error) {
  console.error(error.message);
  process.exit(1);
}

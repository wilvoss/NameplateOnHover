// npm run tester:add -- "Name"      new key, pushed to the Worker; makes the tester's kit
// npm run tester:remove -- "Name"   their key stops working at once
// npm run tester:list
// npm run tester:kit -- "Name"      makes their kit again (same key)
//
// testers.json (next to package.json, never committed) is the list of record: the Worker's
// TESTER_KEYS secret can't be read back, so it's rewritten from this file on every change.
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { DIST, TESTER_DIR, workerUrl, wrangler, writeFile, zipFolder } from "./lib.mjs";

const LIST = path.join(TESTER_DIR, "testers.json");
const UPDATER_DIR = path.join(TESTER_DIR, "updater");
const KIT_FOLDER = "NOH Tester Kit";

function load() {
  return fs.existsSync(LIST) ? JSON.parse(fs.readFileSync(LIST, "utf8")) : { testers: [] };
}
function save(list) {
  fs.writeFileSync(LIST, JSON.stringify(list, null, 2) + "\n");
}
function find(list, name) {
  return list.testers.find((t) => t.name.toLowerCase() === name.toLowerCase());
}
function pushKeys(list) {
  const keys = Object.fromEntries(list.testers.map((t) => [t.key, t.name]));
  wrangler(["secret", "put", "TESTER_KEYS"], { input: JSON.stringify(keys) });
}

// Windows wants CRLF in .cmd files; bash wants LF. Git may have changed either on checkout.
function updaterFile(name) {
  const text = fs.readFileSync(path.join(UPDATER_DIR, name), "utf8").replace(/\r\n/g, "\n");
  return /\.(cmd|ps1|txt)$/.test(name) ? text.replace(/\n/g, "\r\n") : text;
}

function makeKit(tester) {
  const files = [
    "README.txt",
    "Install on Windows.cmd",
    "Uninstall on Windows.cmd",
    "install-windows.ps1",
    "noh-updater.ps1",
    "install-mac.sh",
    "noh-updater.sh",
  ];
  const entries = {};
  for (const name of files) entries[`${KIT_FOLDER}/${name}`] = updaterFile(name);
  entries[`${KIT_FOLDER}/config.txt`] =
    `# Your NOH tester settings. The key is yours alone: please don't share it.\r\n` +
    `name=${tester.name}\r\nurl=${workerUrl()}\r\nkey=${tester.key}\r\n`;
  const safe = tester.name.replace(/[^A-Za-z0-9_-]+/g, "-");
  const file = path.join(DIST, "kits", `NOH-Tester-Kit-${safe}.zip`);
  writeFile(file, zipFolder(entries));
  return file;
}

const [command, ...rest] = process.argv.slice(2);
const name = rest.join(" ").trim();
try {
  const list = load();
  if (command === "add") {
    if (!name) throw new Error('Give a name: npm run tester:add -- "Name"');
    if (find(list, name)) throw new Error(`${name} is already a tester.`);
    const tester = { name, key: crypto.randomBytes(24).toString("base64url"), added: new Date().toISOString() };
    list.testers.push(tester);
    pushKeys(list);
    save(list);
    console.log(`Added ${name}. Send them this kit:\n  ${makeKit(tester)}`);
  } else if (command === "remove") {
    const tester = find(list, name);
    if (!tester) throw new Error(`No tester called ${name}.`);
    list.testers = list.testers.filter((t) => t !== tester);
    pushKeys(list);
    save(list);
    console.log(`Removed ${tester.name}: their updater can no longer download builds.`);
  } else if (command === "kit") {
    const tester = find(list, name);
    if (!tester) throw new Error(`No tester called ${name}.`);
    console.log(makeKit(tester));
  } else if (command === "list") {
    if (!list.testers.length) console.log("No testers yet.");
    for (const t of list.testers) console.log(`${t.name}  (added ${t.added.slice(0, 10)})`);
  } else {
    throw new Error("Use add, remove, list or kit.");
  }
} catch (error) {
  console.error(error.message);
  process.exit(1);
}

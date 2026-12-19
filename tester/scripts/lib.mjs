// Shared by the scripts here.
import fs from "node:fs";
import path from "node:path";
import { zipSync } from "fflate";
import luaparse from "luaparse";

export const TESTER_DIR = path.resolve(import.meta.dirname, "..");
export const ROOT = path.resolve(TESTER_DIR, "..");
export const ADDON = "NameplatesOnHover";
export const ADDON_DIR = path.join(ROOT, ADDON);
export const DIST = path.join(TESTER_DIR, "dist");

// Fixed date for every zip entry, so a zip's bytes depend only on its contents.
const ZIP_TIME = new Date("2026-01-01T00:00:00Z");

export function readVersion() {
  const toc = fs.readFileSync(path.join(ADDON_DIR, `${ADDON}.toc`), "utf8");
  const match = toc.match(/^## Version:\s*(\S+)\s*$/m);
  if (!match) throw new Error("No ## Version: line in the .toc");
  return match[1];
}

// Every add-on file, relative to the add-on folder, with forward slashes.
function addonFiles(dir = ADDON_DIR, prefix = "") {
  const files = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const relative = prefix + entry.name;
    if (entry.isDirectory()) files.push(...addonFiles(path.join(dir, entry.name), relative + "/"));
    else files.push(relative);
  }
  return files.sort();
}

// Parses every .lua file as Lua 5.1 (the game's), so a syntax error never ships.
export function checkLua() {
  const problems = [];
  for (const file of addonFiles().filter((f) => f.endsWith(".lua"))) {
    const source = fs.readFileSync(path.join(ADDON_DIR, file), "utf8");
    try {
      luaparse.parse(source, { luaVersion: "5.1", comments: false, locations: false });
    } catch (error) {
      problems.push(`${ADDON}/${file}: ${error.message}`);
    }
  }
  if (problems.length) throw new Error("Lua syntax errors:\n  " + problems.join("\n  "));
}

// A tester build's number: the UTC date and time, yyyymmddHHMM.
export function buildNumber(date = new Date()) {
  const p = (n) => String(n).padStart(2, "0");
  return Number(
    `${date.getUTCFullYear()}${p(date.getUTCMonth() + 1)}${p(date.getUTCDate())}${p(date.getUTCHours())}${p(date.getUTCMinutes())}`,
  );
}

function channelLua(channel, build) {
  return [
    "local _, ns = ...",
    "",
    "-- Written by the scripts in tester/scripts. See the source copy of this file for what it means.",
    `ns.CHANNEL = "${channel}"`,
    `ns.BUILD = ${build ?? "nil"}`,
    "",
  ].join("\n");
}

// The add-on's files as zip entries: one NameplatesOnHover folder with the add-on and LICENSE.md,
// forward-slash paths, and Channel.lua rewritten for the channel ("release" or "tester").
export function addonEntries(channel, build) {
  const entries = {};
  for (const file of addonFiles()) {
    entries[`${ADDON}/${file}`] = file === "Channel.lua"
      ? Buffer.from(channelLua(channel, build), "utf8")
      : fs.readFileSync(path.join(ADDON_DIR, file));
  }
  entries[`${ADDON}/LICENSE.md`] = fs.readFileSync(path.join(ROOT, "LICENSE.md"));
  return entries;
}

export function zipFolder(entries) {
  const out = {};
  for (const [name, data] of Object.entries(entries)) {
    out[name] = [new Uint8Array(Buffer.isBuffer(data) ? data : Buffer.from(data, "utf8")), { mtime: ZIP_TIME }];
  }
  return Buffer.from(zipSync(out, { level: 9 }));
}

export function writeFile(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, data);
}

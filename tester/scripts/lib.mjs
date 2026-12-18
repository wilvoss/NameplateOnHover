// Shared by the build, publish and tester scripts.
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { spawnSync } from "node:child_process";
import { zipSync } from "fflate";
import luaparse from "luaparse";

export const TESTER_DIR = path.resolve(import.meta.dirname, "..");
export const ROOT = path.resolve(TESTER_DIR, "..");
export const ADDON = "NameplatesOnHover";
export const ADDON_DIR = path.join(ROOT, ADDON);
export const DIST = path.join(TESTER_DIR, "dist");
export const BUCKET = "noh-tester-builds";

// Account-specific settings live in local.json (never committed, since the repo is public; see
// local.example.json), so the repo doesn't name the Cloudflare account behind the Worker.
function localSettings() {
  const file = path.join(TESTER_DIR, "local.json");
  if (!fs.existsSync(file)) throw new Error("tester/local.json is missing: copy local.example.json and fill it in.");
  return JSON.parse(fs.readFileSync(file, "utf8"));
}
export function workerUrl() {
  return localSettings().workerUrl.replace(/\/+$/, "");
}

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
    "-- Written by tester/scripts/build.mjs. See the source copy of this file for what it means.",
    `ns.CHANNEL = "${channel}"`,
    `ns.BUILD = ${build ?? "nil"}`,
    "",
  ].join("\n");
}

// The add-on zip: one NameplatesOnHover folder with the add-on files and LICENSE.md, forward-slash
// paths, and Channel.lua rewritten for the channel ("release" or "tester").
export function buildZip(channel, build) {
  const entries = {};
  for (const file of addonFiles()) {
    const data = file === "Channel.lua"
      ? Buffer.from(channelLua(channel, build), "utf8")
      : fs.readFileSync(path.join(ADDON_DIR, file));
    entries[`${ADDON}/${file}`] = [new Uint8Array(data), { mtime: ZIP_TIME }];
  }
  entries[`${ADDON}/LICENSE.md`] = [new Uint8Array(fs.readFileSync(path.join(ROOT, "LICENSE.md"))), { mtime: ZIP_TIME }];
  return Buffer.from(zipSync(entries, { level: 9 }));
}

export function zipFolder(entries) {
  const out = {};
  for (const [name, data] of Object.entries(entries)) {
    out[name] = [new Uint8Array(Buffer.isBuffer(data) ? data : Buffer.from(data, "utf8")), { mtime: ZIP_TIME }];
  }
  return Buffer.from(zipSync(out, { level: 9 }));
}

export function sha256(buffer) {
  return crypto.createHash("sha256").update(buffer).digest("hex");
}

export function writeFile(file, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, data);
}

export function gitCommit() {
  const head = spawnSync("git", ["rev-parse", "--short", "HEAD"], { cwd: ROOT, encoding: "utf8" });
  const dirty = spawnSync("git", ["status", "--porcelain", "--", ADDON], { cwd: ROOT, encoding: "utf8" });
  return { commit: head.stdout.trim() || "unknown", dirty: dirty.stdout.trim() !== "" };
}

// The Cloudflare token: from the environment, or on Windows from the user's saved environment
// variables (set after this terminal opened).
function cloudflareToken() {
  if (process.env.CLOUDFLARE_API_TOKEN) return process.env.CLOUDFLARE_API_TOKEN;
  if (process.platform === "win32") {
    const query = spawnSync("reg", ["query", "HKCU\\Environment", "/v", "CLOUDFLARE_API_TOKEN"], { encoding: "utf8" });
    const match = query.stdout && query.stdout.match(/CLOUDFLARE_API_TOKEN\s+REG_\w+\s+(\S+)/);
    if (match) return match[1];
  }
  throw new Error("CLOUDFLARE_API_TOKEN isn't set.");
}

// Runs wrangler from this folder. input: text for its stdin (secrets), never shown.
export function wrangler(args, { input } = {}) {
  const bin = path.join(TESTER_DIR, "node_modules", "wrangler", "bin", "wrangler.js");
  const result = spawnSync(process.execPath, [bin, ...args], {
    cwd: TESTER_DIR,
    input,
    stdio: input === undefined ? "inherit" : ["pipe", "inherit", "inherit"],
    env: { ...process.env, CLOUDFLARE_API_TOKEN: cloudflareToken(), CLOUDFLARE_ACCOUNT_ID: localSettings().accountId, WRANGLER_HIDE_BANNER: "true", WRANGLER_SEND_METRICS: "false" },
  });
  if (result.status !== 0) throw new Error(`wrangler ${args[0]} ${args[1] ?? ""} failed`);
}

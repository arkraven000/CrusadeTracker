#!/usr/bin/env node
/**
 * CrusadeTracker build.
 *
 *   dist/Global.bundled.lua            every module in one script
 *   dist/CrusadeTrackerObject.json     one tile holding the tracker: drop it on ANY table
 *   dist/CrusadeTracker.json           a plain table with that tile already on it
 *
 * Usage: node scripts/build.js [--bundle-only]
 */
const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DIST = path.join(ROOT, "dist");
const BUNDLE = path.join(DIST, "Global.bundled.lua");
const { version } = require("../package.json");

function bundle() {
  const cli = path.join(ROOT, "node_modules", ".bin", "luabundler");
  if (!fs.existsSync(cli)) throw new Error("luabundler is missing. Run: npm ci");
  fs.mkdirSync(DIST, { recursive: true });
  execFileSync(cli, ["bundle", path.join("src", "core", "Global.lua"), "-p", "./?.lua", "-o", BUNDLE], { cwd: ROOT, stdio: "inherit", shell: process.platform === "win32" });
  return fs.readFileSync(BUNDLE, "utf8");
}

// A built-in block, so nothing has to be downloaded or hosted.
const tile = (script) => ({
  Name: "BlockRectangle",
  GUID: "c40ade",
  Nickname: "Crusade Tracker",
  Description: `Version ${version}. Holds your campaign.\nUse the CRUSADE tab at the right of the screen, or type !crusade.\nRight-click > Save Object to take the campaign to another table.`,
  Transform: { posX: 0, posY: 1.5, posZ: 0, rotX: 0, rotY: 0, rotZ: 0, scaleX: 1.5, scaleY: 0.4, scaleZ: 1.5 },
  ColorDiffuse: { r: 0.78, g: 0.6, b: 0.23 },
  Locked: false,
  Grid: false,
  Snap: false,
  Autoraise: true,
  Sticky: false,
  Tooltip: true,
  LuaScript: script,
  LuaScriptState: "",
  XmlUI: "",
});

const write = (name, data) => {
  const file = path.join(DIST, name);
  fs.writeFileSync(file, JSON.stringify(data, null, 2));
  console.log(`${path.relative(ROOT, file)}  ${(fs.statSync(file).size / 1024).toFixed(0)} KB`);
};

const script = bundle();
console.log(`${path.relative(ROOT, BUNDLE)}  ${(script.length / 1024).toFixed(0)} KB`);
if (!process.argv.includes("--bundle-only")) {
  const save = JSON.parse(fs.readFileSync(path.join(ROOT, "tts_template", "save_template.json"), "utf8"));
  write("CrusadeTrackerObject.json", { SaveName: "Crusade Tracker", ObjectStates: [tile(script)] });
  write("CrusadeTracker.json", { ...save, SaveName: "Crusade Campaign Tracker", ObjectStates: [tile(script)] });
}

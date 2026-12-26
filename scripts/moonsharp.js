#!/usr/bin/env node
/* Prepares MoonSharp, the Lua interpreter Tabletop Simulator uses, in .cache/
 * and prints the command that runs a script on it. Needs mono (packages
 * mono-mcs and mono-runtime) and, the first time, access to api.nuget.org. */
const { execFileSync, spawnSync } = require("child_process");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const root = path.resolve(__dirname, "..");
const cache = path.join(root, ".cache", "moonsharp");
const URL_ = "https://api.nuget.org/v3-flatcontainer/moonsharp/2.0.0/moonsharp.2.0.0.nupkg";
const SHA256 = "6be871a1c30b36503900737d0b2c5c769942286a6e865d96a2a6912ca45ae060";
const DLL = "lib/net40-client/MoonSharp.Interpreter.dll";

const has = (cmd) => !spawnSync(cmd, ["--version"], { stdio: "ignore" }).error;

/** @returns {string[]|null} Command and leading arguments, or null without mono */
function prepare() {
  if (!has("mono") || !has("mcs")) return null;
  const source = path.join(root, "tests", "harness", "moonsharp", "host.cs");
  const exe = path.join(cache, "host.exe");
  fs.mkdirSync(cache, { recursive: true });
  if (!fs.existsSync(path.join(cache, "MoonSharp.Interpreter.dll"))) {
    const pkg = path.join(cache, "moonsharp.nupkg");
    execFileSync("curl", ["-fsSL", "--retry", "3", "-o", pkg, URL_]);
    const sum = crypto.createHash("sha256").update(fs.readFileSync(pkg)).digest("hex");
    if (sum !== SHA256) throw new Error("The MoonSharp package is not the expected one: " + sum);
    execFileSync("unzip", ["-o", "-j", "-q", pkg, DLL, "-d", cache]);
  }
  if (!fs.existsSync(exe) || fs.statSync(exe).mtimeMs < fs.statSync(source).mtimeMs) {
    execFileSync("mcs", ["-r:" + path.join(cache, "MoonSharp.Interpreter.dll"), "-out:" + exe, source]);
  }
  return ["mono", exe, "tests/harness/moonsharp/compat.lua"];
}

module.exports = { prepare };
if (require.main === module) console.log((prepare() || ["mono is not installed"]).join(" "));

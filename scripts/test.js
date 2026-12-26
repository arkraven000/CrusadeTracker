#!/usr/bin/env node
/* Runs the headless tests on Lua 5.1 and on MoonSharp (what Tabletop Simulator
 * uses), then the crawler for every menu entry at once.
 * Set CI or MOONSHARP=1 to fail, not skip, when mono is missing. */
const { spawn } = require("child_process");
const fs = require("fs");
const path = require("path");
const os = require("os");
const cwd = path.resolve(__dirname, "..");
const lua = process.env.LUA || "lua5.1";
const MENU = ["Dashboard", "Forces", "Record battle", "Battles", "Map", "Campaign", "Requisitions", "Statistics", "Log", "Rules", "Settings"];

const run = (cmd, args) => new Promise((done) => {
  const p = spawn(cmd, args, { cwd });
  let out = "";
  p.stdout.on("data", (d) => (out += d));
  p.stderr.on("data", (d) => (out += d));
  p.on("error", (e) => done([1, `${cmd}: ${e.message}. Install Lua 5.1 or set LUA.\n`]));
  p.on("close", (code) => done([code === 0 ? 0 : 1, code === 0 ? out : `FAIL ${args.join(" ")}\n${out}`]));
});

(async () => {
  let failed = 0;
  if (!fs.existsSync(path.join(cwd, "dist", "Global.bundled.lua"))) console.log("dist/ is missing: the bundle is not tested. Run npm run build first.");
  const moon = require("./moonsharp").prepare();
  if (!moon) {
    console.log("mono is missing: NOT tested on MoonSharp, the interpreter the game uses.");
    if (process.env.CI || process.env.MOONSHARP) failed = 1;
  }
  const jobs = [
    ["Lua 5.1", lua, ["tests/run.lua"]],
    ...(moon ? [1, 2, 3, 4].map((n) => [`MoonSharp, part ${n} of 4`, moon[0], [...moon.slice(1), "tests/run.lua", `${n}/4`]]) : []),
    ...MENU.map((m) => ["", lua, ["tests/crawl.lua", m]]),
  ];
  const worker = async () => {
    for (let job; (job = jobs.shift()); ) {
      const [code, out] = await run(job[1], job[2]);
      failed += code;
      process.stdout.write((job[0] && `${job[0]}: `) + out);
    }
  };
  await Promise.all(Array.from({ length: Math.max(2, os.cpus().length) }, worker));
  process.exit(failed ? 1 : 0);
})();

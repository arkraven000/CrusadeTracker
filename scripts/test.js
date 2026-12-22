#!/usr/bin/env node
/* Runs the headless Lua tests, then the crawler for every menu entry at once. */
const { spawn } = require("child_process");
const path = require("path");
const os = require("os");
const cwd = path.resolve(__dirname, "..");
const lua = process.env.LUA || "lua5.1";
const MENU = ["Dashboard", "Forces", "Record battle", "Battles", "Map", "Campaign", "Requisitions", "Statistics", "Log", "Rules", "Settings"];

const run = (args) => new Promise((done) => {
  const p = spawn(lua, args, { cwd });
  let out = "";
  p.stdout.on("data", (d) => (out += d));
  p.stderr.on("data", (d) => (out += d));
  p.on("error", (e) => done([1, `${lua}: ${e.message}. Install Lua 5.1 or set LUA.\n`]));
  p.on("close", (code) => done([code === 0 ? 0 : 1, code === 0 ? out : `FAIL ${args.join(" ")}\n${out}`]));
});

(async () => {
  const jobs = [["tests/run.lua"], ...MENU.map((m) => ["tests/crawl.lua", m])];
  let failed = 0;
  const worker = async () => {
    for (let job; (job = jobs.shift()); ) {
      const [code, out] = await run(job);
      failed += code;
      process.stdout.write(out);
    }
  };
  await Promise.all(Array.from({ length: Math.max(2, os.cpus().length) }, worker));
  process.exit(failed ? 1 : 0);
})();

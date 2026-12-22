/* Lays out every screen the way TTS (Unity) does, fails on any layout problem,
 * and saves pictures. Usage: node tests/screens.js [output folder] [name filter] */
const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");
const root = path.resolve(__dirname, "..");
const out = path.resolve(process.argv[2] || path.join(root, "screenshots"));
const filter = process.argv[3] ? new RegExp(process.argv[3]) : /./;

(async () => {
  const lines = execFileSync(process.env.LUA || "lua5.1", ["tests/screens.lua"], { cwd: root, maxBuffer: 1 << 28 }).toString().trim().split("\n");
  const scenes = lines.map((l) => JSON.parse(l)).filter((s) => filter.test(s.name));
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});
  let problems = 0;
  const worker = async () => {
    const page = await browser.newPage({ viewport: { width: 1920, height: 1080 }, deviceScaleFactor: Number(process.env.SCALE || 1) });
    await page.setContent("<body style='margin:0;background:#2b3a2e'></body>");
    await page.addScriptTag({ path: path.join(__dirname, "harness", "layout.js") });
    for (let s; (s = scenes.shift()); ) {
      const issues = await page.evaluate(([ui, viewer]) => window.renderTTS(ui, { width: 1920, height: 1080, viewer }), [s.ui, s.viewer]);
      problems += issues.length;
      if (issues.length) console.log(`${s.name}\n` + issues.map((i) => `  ${i.kind}: ${i.detail}`).join("\n"));
      const window_ = s.name === "00-closed" ? {} : { clip: { x: 490, y: 145, width: 940, height: 790 } };
      await page.screenshot({ path: path.join(out, s.name + ".png"), ...window_ });
    }
  };
  const total = scenes.length;
  await Promise.all([worker(), worker(), worker()]);
  await browser.close();
  console.log(`${total} screens, ${problems} layout problems`);
  process.exit(problems ? 1 : 0);
})();

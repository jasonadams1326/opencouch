// Takes the still screenshots and the video's frames from site/index.html. Run through scripts/shoot.sh.
const { chromium } = require(process.env.HOME + "/.local/lib/node_modules/@playwright/cli/node_modules/playwright-core"), fs = require("fs")
const R = require("path").resolve(__dirname, ".."), T = R + "/.build/shoot/", U = "file://" + R + "/site/index.html", FPS = 25, N = +process.env.N || 4
;(async () => {
  const b = await chromium.launch(); fs.rmSync(T + "frames", { recursive: true, force: true }); fs.mkdirSync(T + "frames", { recursive: true })
  const still = async (name, f) => { const p = await b.newPage({ viewport: { width: 1280, height: 960 } }); await p.goto(U + "?shoot=still"); await p.evaluate(() => document.fonts.ready); await p.evaluate(f); await p.screenshot({ path: `${R}/docs/images/${name}.png` }); await p.close() }
  await Promise.all([still("voice", () => { press("r2"); say("Hold R2 and talk") }), still("agent", () => { press("l2"); wheel.aim = "left"; say("Aim a stick, let go"); draw() })])
  // The button map in the README, from the page as visitors see it.
  const map = await b.newPage({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: 2 })
  await map.goto(U); await map.evaluate(() => document.fonts.ready)
  await map.addStyleTag({ content: ".play h2, .caption { display: none } main > .play { padding: 28px 28px 34px !important }" })
  await map.locator(".play").screenshot({ path: `${R}/docs/images/buttons.png` }); await map.close()
  const part = async k => {
    const p = await b.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1.5 })
    await p.clock.install({ time: 0 }); await p.goto(U + "?shoot=film"); await p.evaluate(() => document.fonts.ready); await p.clock.pauseAt(1000)
    const total = await p.evaluate(() => { play(scenes.film); return scenes.film.reduce((a, s) => a + s[0], 0) }), n = Math.floor(total / 1000 * FPS), from = Math.floor(n * k / N), to = Math.floor(n * (k + 1) / N)
    for (let i = 0; i < to; i++) { if (i >= from) await p.screenshot({ path: `${T}frames/${String(i).padStart(4, "0")}.jpg`, type: "jpeg", quality: 95 }); await p.clock.runFor(1000 / FPS) }
    return n
  }
  console.log("frames", await Promise.all([...Array(N).keys()].map(part))); await b.close()
})()

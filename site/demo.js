// A small imitation of the app, driven by the drawn controller or a real one.
const $ = s => document.querySelector(s), later = (f, ms) => setTimeout(f, ms)
const says = ["Add dark mode and write a test for it", "Why is the login test flaky? Fix it", "Rename the billing module, then open a PR"]
const replies = [["● Reading src/theme.ts", "● Edited 3 files", "Dark mode is in, and the test passes."], ["● Running the test 20 times", "● Found a race in the setup", "Fixed. 20 out of 20 passes."], ["● Renamed 14 files", "● Opened a pull request", "Done. It's ready for review."]]
const repos = ["recipe-box", "garden-planner", "soundtrack", "dotfiles"]
const agent = (codex, log = []) => ({ codex, log, draft: "" })
let tabs = [{ name: "recipe-box", panes: [agent(false, [["me", "› Speed up the search page"], ["do", "● Added an index"], ["", "Search is about 4x faster now."]])] }]
let tab = 0, sel = 0, zoom = false, size = 1, auto = false, listening = false, hud = null, menu = null, wheel = null, spoken = 0, hudTimer, l1Used = false
const down = new Set(), pane = () => tabs[tab].panes[sel]
const esc = s => s.replace(/[&<]/g, c => ({ "&": "&amp;", "<": "&lt;" })[c])

function say(text) { $("#caption").textContent = text }
function flash(text, color, ms = 1600) { hud = { text, color }; clearTimeout(hudTimer); if (ms) hudTimer = later(() => { hud = null; draw() }, ms) }

const slices = { down: ["✕ Claude", "pane"], up: ["△ Claude", "tab"], left: ["□ Codex", "pane"], right: ["○ Codex", "tab"] }
function wheelSVG() {
  const at = { up: [100, 40, "M100 100 36 36A90 90 0 0 1 164 36Z"], right: [158, 97, "M100 100 164 36A90 90 0 0 1 164 164Z"], down: [100, 155, "M100 100 164 164A90 90 0 0 1 36 164Z"], left: [42, 97, "M100 100 36 164A90 90 0 0 1 36 36Z"] }
  return `<div class="wheel"><svg viewBox="0 0 200 200">${Object.entries(at).map(([d, [x, y, p]]) => `<g class="${wheel.aim === d ? "lit" : ""}"><path d="${p}" fill="${wheel.aim === d ? "#4a94ff" : "#2a2d3d"}" stroke="#12141c" stroke-width="5"/><text x="${x}" y="${y}">${slices[d][0]}</text><text x="${x}" y="${y + 15}">${slices[d][1]}</text></g>`).join("")}</svg></div>`
}
function draw() {
  const t = tabs[tab], shown = zoom ? [pane()] : t.panes
  $("#screen").innerHTML = `<div class="tabs">${tabs.map((x, i) => `<span class="${i === tab ? "on" : ""}">${x.name}</span>`).join("")}</div>
    <div class="panes" style="font-size:${size}em">${shown.map(p => `<div class="pane ${p.codex ? "codex" : "claude"} ${p === pane() ? "on" : ""}"><div class="who">${p.codex ? "Codex" : "Claude Code"}</div><div class="log">${p.log.slice(-5).map(([c, s]) => `<div class="${c}">${esc(s)}</div>`).join("")}</div><div class="draft">${p.codex ? "›" : "❯"} ${esc(p.draft)}</div></div>`).join("")}</div>
    ${wheel ? wheelSVG() : ""}${menu ? `<div class="menu"><b>${menu.title}</b>${menu.rows.map((r, i) => `<span class="${i === menu.at ? "sel" : ""}" data-row="${i}">${r[0]}</span>`).join("")}<small>${menu.hint}</small></div>` : ""}
    ${hud ? `<div class="hud" style="--dot:${hud.color}"><i></i>${hud.text}</div>` : ""}`
  document.documentElement.style.setProperty("--bar", listening ? "var(--red)" : auto ? "var(--green)" : "var(--blue)")
  document.querySelectorAll("#pad [data-b]").forEach(e => e.classList.toggle("down", down.has(e.dataset.b)))
  document.querySelectorAll("#pad [data-k]").forEach(e => e.classList.toggle("lit", down.has(e.dataset.k) || (e.dataset.k === "dpad" && Object.keys(dirs).some(d => down.has(d)))))
}

function send() {
  const p = pane()
  if (!p.draft) return
  const r = replies[Math.max(0, says.indexOf(p.draft))]
  p.log.push(["me", "› " + p.draft]); p.draft = ""
  const run = p.run = {}
  r.forEach((s, i) => later(() => { if (p.run === run) { p.log.push([i < 2 ? "do" : "", s]); draw() } }, 700 + i * 800))
}
function listen() { listening = true; flash("Listening", "var(--red)", 0) }
function heard() {
  listening = false; hud = null
  pane().draft = says[spoken++ % says.length]
  if (auto) { flash("Sending…", "var(--green)", 700); later(() => { send(); draw() }, 600) }
}
function open(codex, newTab) {
  if (newTab) { if (tabs.length > 3) tabs.pop(); tabs.push({ name: tabs[tab].name, panes: [agent(codex)] }); tab = tabs.length - 1; sel = 0 }
  else { const t = tabs[tab].panes; if (t.length > 2) t.pop(); t.push(agent(codex)); sel = t.length - 1 }
  zoom = false
}
function closeWheel(d) { wheel = null; if (d) open(d === "left" || d === "right", d === "up" || d === "right") }
function move(n) {
  const t = tabs[tab].panes
  if (t[sel + n]) sel += n
  else if (tabs.length > 1) { tab = (tab + n + tabs.length) % tabs.length; sel = n > 0 ? 0 : tabs[tab].panes.length - 1 }
  else sel = (sel + n + t.length) % t.length
  zoom = false
}
const pick = (title, rows, hint = "✕ choose    ○ cancel") => { menu = { title, rows, hint, at: 0 } }
function closing() {
  const ask = (q, go) => () => pick(q, [["Yes, close it", go], ["No", () => {}]])
  const rows = [["This whole tab", ask("Close this whole tab?", () => { if (tabs.length > 1) { tabs.splice(tab, 1); tab = 0 } else tabs[0].panes = [agent(false)]; sel = 0 })]]
  if (tabs[tab].panes.length > 1) rows.unshift(["This pane", ask("Close this pane?", () => { tabs[tab].panes.splice(sel, 1); sel = 0 })])
  pick("Close", rows)
}
const resume = () => pick("Resume a conversation", ["Fix the checkout bug", "Plan the new API", "Tidy the README"].map(s => [s, () => { pane().log = [["", "Picked up where you left off: " + s]] }]))
const dirs = { dup: "up", ddown: "down", dleft: "left", dright: "right" }, faces = { cross: "down", triangle: "up", square: "left", circle: "right" }

const names = { r2: "R2: hold to talk", l2: "L2: hold for a new agent", l1: "L1: focus this pane", r1: "R1: auto-send", cross: "✕: send", circle: "○: stop", square: "□: clear the prompt", triangle: "△: new agent in any repo", create: "Create: start or stop talking", options: "Options: main menu", touchpad: "Touchpad: agent mode", ps: "PS: other apps, and back", lstick: "Left stick: next pane or tab", rstick: "Right stick: scroll", l3: "Press left stick: resume a conversation", r3: "Press right stick: close a pane or tab", dup: "D-pad: arrow keys", ddown: "D-pad: arrow keys", dleft: "D-pad: arrow keys", dright: "D-pad: arrow keys" }

function press(b) {
  if (down.has(b)) return
  down.add(b)
  // The page shows only the controller: light the button and say what it does. The video has the terminal too.
  if (!shooting) {
    if (names[b]) say(names[b])
    if (b === "r1") auto = !auto
    else if (b === "r2") listening = true
    else if (b === "create") listening = !listening
    return draw()
  }
  say((menu || wheel) && b === "cross" ? "✕: choose" : (menu || wheel) && b === "circle" ? "○: cancel" : names[b])
  if (listening && !(b === "create" || b === "r2")) return draw()
  if (wheel) { if (faces[b]) closeWheel(faces[b]); else if (dirs[b]) wheel.aim = dirs[b]; return draw() }
  if (menu) {
    const m = menu, n = m.rows.length
    if (b === "dup") m.at = (m.at + n - 1) % n
    else if (b === "ddown" || b === "lstick") m.at = (m.at + 1) % n
    else if (b === "cross") { menu = null; m.rows[m.at][1]() }
    else if (b === "circle" || b === "options") menu = null
    return draw()
  }
  if (b === "r2") listen()
  else if (b === "create") listening ? heard() : listen()
  else if (b === "l2") wheel = { aim: null }
  else if (b === "l1") l1Used = false
  else if (b === "r1") { auto = !auto; flash(auto ? "Auto-send on" : "Auto-send off", auto ? "var(--green)" : "var(--blue)") }
  else if (b === "cross") send()
  else if (b === "circle") pane().run = null
  else if (b === "square") pane().draft = ""
  else if (b === "triangle") pick("New Claude", repos.map(r => [r, () => { open(false, true); tabs[tab].name = r }]), "✕ open in a new tab    ○ cancel")
  else if (b === "options") pick("Open Couch", [["New", () => { wheel = { aim: "down" } }], ["Resume a conversation", resume], ["Close pane or tab", closing], ["Turn auto-send " + (auto ? "off" : "on"), () => press("r1")]], "✕ choose    ○ close")
  else if (b === "touchpad") flash("Plan mode", "#8fc1ff")
  else if (b === "ps") flash("Go to another window", "#8fc1ff")
  else if (b === "lstick") move(1)
  else if (b === "l3") resume()
  else if (b === "r3") closing()
  else if ((b === "dup" || b === "ddown") && down.has("l1")) { l1Used = true; size = Math.min(1.6, Math.max(.8, size + (b === "dup" ? .1 : -.1))); say("L1 + D-pad: text size") }
  draw()
}
function release(b) {
  if (!down.delete(b)) return
  if (!shooting) { if (b === "r2") listening = false; return draw() }
  if (b === "r2" && listening) heard()
  if (b === "l2" && wheel) closeWheel(wheel.aim)
  if (b === "l1" && !l1Used && !menu && !wheel) zoom = !zoom && tabs[tab].panes.length > 1
  draw()
}

// The controller
const g = (b, label, inner, hit) => `<g data-b="${b}" role="button" tabindex="0" aria-label="${label}" ${hit ? `style="--hit:${hit}"` : ""}>${inner}</g>`
const face = (b, label, x, y, sym, hit) => g(b, label, `<circle class="cap" cx="${x}" cy="${y}" r="22" fill="#fff" stroke="#cfd6e6" stroke-width="2"/><g class="sym" transform="translate(${x} ${y})" fill="none" stroke="#5a6280" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round">${sym}</g>`, hit)
const arrow = (b, label, r) => g(b, label, `<path class="cap" transform="rotate(${r} 374 300)" d="M360 260q0-5 5-5h18q5 0 5 5v18l-14 14-14-14z" fill="#fff" stroke="#cfd6e6" stroke-width="2"/>`)
const stick = (b, label, x) => g(b, label, `<circle cx="${x}" cy="400" r="46" fill="#23233f"/><circle class="cap stick" cx="${x}" cy="400" r="33" fill="#3a3a5e" stroke="#55557f" stroke-width="3"/>`)
$("#pad").innerHTML = `
  ${g("l2", "L2", `<path class="cap" d="M352 196v-26q0-22 24-22h44q28 0 28 22v26z" fill="#3d4f7d"/><text x="400" y="180" text-anchor="middle" font-size="17" font-weight="800" fill="#cfd6e6">L2</text>`)}
  ${g("r2", "R2", `<path class="cap" d="M752 196v-26q0-22 28-22h44q24 0 24 22v26z" fill="#3d4f7d"/><text x="800" y="180" text-anchor="middle" font-size="17" font-weight="800" fill="#cfd6e6">R2</text>`, "var(--red)")}
  ${g("l1", "L1", `<rect class="cap" x="346" y="200" width="106" height="26" rx="9" fill="#55699c"/>`)}${g("r1", "R1", `<rect class="cap" x="748" y="200" width="106" height="26" rx="9" fill="#55699c"/>`, "var(--green)")}
  <path d="M370 215H830C900 215 925 270 940 350 958 445 950 545 895 545 845 545 825 455 775 455H425C375 455 355 545 305 545 250 545 242 445 260 350 275 270 300 215 370 215Z" fill="#f4f6fb"/>
  <path d="M486 344Q600 336 714 344L772 455H428Z" fill="#23233f"/>
  <path class="light" d="M489 222q-8 60 7 112l7-1q-14-54-7-111zM711 222q8 60-7 112l-7-1q14-54 7-111z"/>
  ${g("touchpad", "Touchpad", `<path class="cap" d="M502 220H698q8 58-6 106-4 10-14 10H522q-10 0-14-10-14-48-6-106z" fill="#fff" stroke="#cfd6e6" stroke-width="2"/>`)}
  ${g("create", "Create", `<rect x="450" y="222" width="34" height="46" fill="transparent"/><rect class="cap" x="461" y="230" width="13" height="30" rx="6.5" fill="#aab3cc"/>`, "var(--red)")}${g("options", "Options", `<rect x="716" y="222" width="34" height="46" fill="transparent"/><rect class="cap" x="726" y="230" width="13" height="30" rx="6.5" fill="#aab3cc"/>`)}
  ${arrow("dup", "D-pad up", 0)}${arrow("dright", "D-pad right", 90)}${arrow("ddown", "D-pad down", 180)}${arrow("dleft", "D-pad left", 270)}
  ${stick("lstick", "Left stick", 480)}${stick("rstick", "Right stick", 720)}
  ${g("ps", "PS", `<circle class="cap" cx="600" cy="392" r="15" fill="#55557f"/>`)}
  ${face("triangle", "Triangle", 826, 252, '<path d="M0-10 10 7H-10Z"/>', "var(--green)")}${face("circle", "Circle", 874, 300, '<circle r="9.5"/>', "var(--red)")}${face("cross", "Cross", 826, 348, '<path d="M-8-8 8 8M8-8-8 8"/>')}${face("square", "Square", 778, 300, '<rect x="-8.5" y="-8.5" width="17" height="17"/>', "#d35fa8")}`

// Labels around the controller, read from the list that small screens show instead. Each: side, label position, line to the button
const spots = {
  l2: ["end", 200, 150, "210 150 350 172"], l1: ["end", 200, 226, "210 226 290 213 344 213"], dpad: ["end", 200, 316, "210 316 290 300 344 300"], lstick: ["end", 200, 402, "210 402 446 402"],
  create: ["end", 480, 70, "467 104 467 230"], touchpad: ["middle", 600, 70, "600 104 600 222"], options: ["start", 720, 70, "733 104 733 230"], ps: ["middle", 600, 582, "600 548 600 408"],
  r2: ["start", 1000, 150, "990 150 850 172"], r1: ["start", 1000, 214, "990 214 856 213"], triangle: ["start", 1000, 270, "990 270 930 252 849 252"], circle: ["start", 1000, 326, "990 326 940 302 897 302"], cross: ["start", 1000, 382, "990 382 900 348 849 348"], square: ["start", 1000, 438, "990 438 800 388 780 323"], rstick: ["start", 1000, 508, "990 508 860 440 762 414"],
}
const wrap = s => s.split(" ").reduce((l, w) => ((l.at(-1) + " " + w).length > 36 ? l.push(w) : l.push((l.pop() + " " + w).trim()), l), [""])
$("#pad").innerHTML += `<g class="labels" aria-hidden="true">${[...document.querySelectorAll("#map div")].map(d => {
  const [side, x, y, line] = spots[d.dataset.k]
  return `<g data-k="${d.dataset.k}"><polyline points="${line}"/><text x="${x}" y="${y}" text-anchor="${side}"><tspan class="key">${d.children[0].textContent}</tspan>${wrap(d.children[1].textContent).map(l => `<tspan x="${x}" dy="25">${l}</tspan>`).join("")}</text></g>`
}).join("")}</g>`
const wide = matchMedia("(min-width: 901px)"), fit = () => $("#pad").setAttribute("viewBox", wide.matches && !shooting ? "-210 24 1620 600" : "232 142 736 424")
const shooting = new URLSearchParams(location.search).has("shoot")
wide.addEventListener("change", fit); fit()

$("#pad").addEventListener("pointerdown", e => { const b = e.target.closest("[data-b]")?.dataset.b; if (b) { stop(); press(b) } })
const letGo = () => [...down].forEach(release)
addEventListener("pointerup", letGo); addEventListener("pointercancel", letGo); addEventListener("blur", letGo)
$("#pad").addEventListener("keydown", e => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); stop(); press(e.target.dataset.b) } })
$("#pad").addEventListener("keyup", letGo)
$("#screen").addEventListener("click", e => { const r = e.target.closest("[data-row]"); if (r && menu) { const f = menu.rows[r.dataset.row][1]; menu = null; f(); draw() } })

// A real controller
const std = ["cross", "circle", "square", "triangle", "l1", "r1", "l2", "r2", "create", "options", "l3", "r3", "dup", "ddown", "dleft", "dright", "ps", "touchpad"]
let was = [], flicked = false
function poll() {
  const p = [...navigator.getGamepads()].find(Boolean)
  if (!p) return
  p.buttons.forEach((b, i) => { if (std[i] && b.pressed !== !!was[i]) { stop(); b.pressed ? press(std[i]) : release(std[i]) } was[i] = b.pressed })
  const [x, y] = p.axes, far = Math.max(Math.abs(x), Math.abs(y))
  if (wheel && far > .5) { wheel.aim = Math.abs(x) > Math.abs(y) ? (x > 0 ? "right" : "left") : y > 0 ? "down" : "up"; draw() }
  else if (!wheel && !flicked && far > .65) { flicked = true; stop(); if (menu) { menu.at = (menu.at + (y > 0 ? 1 : menu.rows.length - 1)) % menu.rows.length } else if (Math.abs(x) > .65) { move(x > 0 ? 1 : -1); say(names.lstick) } draw() }
  if (far < .3) flicked = false
  requestAnimationFrame(poll)
}
addEventListener("gamepadconnected", () => { say("Your controller works here. Press anything"); poll() })

// Played to record the video
let script = 0
function stop() { script++ }
async function play(steps) {
  stop(); letGo(); menu = wheel = null; draw()
  const mine = script
  for (const [ms, f, text] of steps) { await new Promise(r => later(r, ms)); if (mine !== script) return; f(); if (text) say(text); draw() }
}
const P = b => () => press(b), R = b => () => release(b), aim = d => () => { if (wheel) wheel.aim = d }
const scenes = {
  talk: [[500, P("r2"), "Hold R2 and talk"], [2200, R("r2"), "Let go"], [900, P("cross"), "✕ sends it"], [200, R("cross")], [2800, () => {}, "Done. You never sat up"]],
  agent: [[500, P("l2"), "Hold L2 for a new agent"], [900, aim("down"), "Aim a stick"], [700, aim("left")], [1000, R("l2"), "Let go: Codex, in the same folder"], [1700, () => {}]],
}
scenes.film = [...scenes.talk, [1300, () => {}], ...scenes.agent, [300, P("r1"), "R1 turns on auto-send"], [200, R("r1")], [1500, P("r2"), "Hold R2 and talk"], [2000, R("r2"), "Let go. That's it"], [3900, P("lstick"), "Left stick moves between agents"], [250, R("lstick")], [1500, P("triangle"), "△ starts one in any repo"], [200, R("triangle")], [700, P("ddown")], [200, R("ddown")], [700, P("cross")], [200, R("cross")], [2200, () => {}, "Code from the couch"], [1200, () => {}]]
for (const b of document.querySelectorAll("[data-copy]")) {
  const label = b.textContent
  b.onclick = async () => { await navigator.clipboard.writeText($("#cmd").textContent); b.textContent = "Copied"; setTimeout(() => b.textContent = label, 1500) }
}

say("Press the buttons, or connect a controller"); draw()
const mode = new URLSearchParams(location.search).get("shoot")
if (mode) document.documentElement.classList.add("shoot", ...(mode === "film" ? [] : ["still"]))
if (mode || matchMedia("(prefers-reduced-motion: reduce)").matches) { $("#film").autoplay = false; $("#film").pause() }

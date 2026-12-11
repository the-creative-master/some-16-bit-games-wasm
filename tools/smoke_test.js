#!/usr/bin/env node
/**
 * Headless smoke test for the game HTML.
 *
 * Boots the page in a minimal DOM stub, waits for WebAssembly + SVG art to
 * load, presses Start, runs a few animation frames, and exercises the
 * embedded physics module directly. No dependencies.
 *
 * Usage:
 *   node tools/smoke_test.js                 # tests WebPlatformer.html
 *   node tools/smoke_test.js index.html       # tests the multi-file version
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const target = process.argv[2] || "WebPlatformer.html";
const htmlPath = path.resolve(ROOT, target);
const dir = path.dirname(htmlPath);

if (!fs.existsSync(htmlPath)) {
  console.error(`FAIL: ${target} not found — run tools/build_single.py first`);
  process.exit(1);
}

const html = fs.readFileSync(htmlPath, "utf8");

/* ---------- collect the scripts to execute ---------- */

const scripts = [];
const scriptRe = /<script\b([^>]*)>([\s\S]*?)<\/script>/gi;
let m;
while ((m = scriptRe.exec(html))) {
  if (/\bsrc\s*=/.test(m[1])) continue; // external (WABT CDN, main.js, ...)
  scripts.push({ label: `${target} inline script`, code: m[2] });
}
if (scripts.length === 0) {
  const mainJs = path.join(dir, "main.js");
  if (!fs.existsSync(mainJs)) {
    console.error("FAIL: no inline scripts and no main.js next to the target");
    process.exit(1);
  }
  scripts.push({ label: "main.js", code: fs.readFileSync(mainJs, "utf8") });
}

/* ---------- DOM / browser stubs ---------- */

const failures = [];
function check(cond, msg) {
  if (cond) console.log(`  ok  ${msg}`);
  else {
    console.log(`  FAIL ${msg}`);
    failures.push(msg);
  }
}

function makeClassList() {
  const set = new Set();
  return {
    add: (c) => set.add(c),
    remove: (c) => set.delete(c),
    contains: (c) => set.has(c),
    toggle: (c, force) => {
      const want = force === undefined ? !set.has(c) : !!force;
      if (want) set.add(c);
      else set.delete(c);
      return want;
    },
  };
}

let drawCalls = 0;
const ctxStub = {
  createLinearGradient: () => ({ addColorStop() {} }),
  fillRect() { drawCalls++; },
  drawImage() { drawCalls++; },
  save() {}, restore() {}, translate() {}, scale() {}, rotate() {},
  fillText() { drawCalls++; },
  strokeText() { drawCalls++; },
  beginPath() {}, moveTo() {}, lineTo() {},
  stroke() { drawCalls++; },
  strokeRect() { drawCalls++; },
};

// Surface errors the page logs while booting.
const pageErrors = [];
const realConsoleError = console.error.bind(console);
console.error = (...args) => {
  pageErrors.push(args.map((a) => (a && a.stack) || String(a)).join(" "));
  realConsoleError(...args);
};

const elements = new Map();
function element(id) {
  if (!elements.has(id)) {
    elements.set(id, {
      id,
      textContent: "",
      classList: makeClassList(),
      listeners: {},
      addEventListener(type, fn) { (this.listeners[type] ||= []).push(fn); },
      dispatch(type, ev) { (this.listeners[type] || []).forEach((fn) => fn(ev)); },
      width: 960,
      height: 540,
      getContext: (kind) => (kind === "2d" ? ctxStub : null),
    });
  }
  return elements.get(id);
}
// The page starts with the overlay visible (no "hidden" class).
element("overlay");
// The crafting bench starts hidden (minecraft/index.html markup).
element("craft").classList.add("hidden");

class ImageStub {
  set src(value) {
    this._src = value;
    let bytes = null;
    try {
      if (value.startsWith("data:")) {
        const comma = value.indexOf(",");
        const meta = value.slice(0, comma);
        const payload = value.slice(comma + 1);
        // Browsers accept both encodings: base64 and percent-encoded text.
        bytes = meta.includes("base64")
          ? Buffer.from(payload, "base64")
          : Buffer.from(decodeURIComponent(payload), "utf8");
      } else {
        bytes = fs.readFileSync(path.resolve(dir, value));
      }
    } catch (err) {
      queueMicrotask(() => this.onerror && this.onerror(err));
      return;
    }
    const text = bytes.toString("utf8", 0, Math.min(bytes.length, 200)).trimStart();
    if (!text.startsWith("<") || !text.includes("svg")) {
      queueMicrotask(() => this.onerror(new Error(`not an SVG: ${value.slice(0, 60)}`)));
      return;
    }
    queueMicrotask(() => this.onload && this.onload());
  }
  get src() { return this._src; }
}

let clock = 0;
const rafQueue = [];
const windowListeners = new Map();

global.window = globalThis;
global.document = {
  getElementById: element,
  querySelector: (sel) => (sel === "h1 img" ? element("title-img") : null),
};
global.Image = ImageStub;
global.performance = { now: () => clock };
global.requestAnimationFrame = (fn) => { rafQueue.push(fn); return rafQueue.length; };
global.location = { reload() {} };
global.addEventListener = (type, fn) => {
  (windowListeners.get(type) || windowListeners.set(type, []).get(type)).push(fn);
};
global.removeEventListener = () => {};
global.fetch = async (url) => {
  const p = path.resolve(dir, url);
  if (!fs.existsSync(p)) return { ok: false, status: 404 };
  const buf = fs.readFileSync(p);
  return {
    ok: true,
    status: 200,
    arrayBuffer: async () => buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength),
  };
};
function dispatchWindow(type, ev) {
  (windowListeners.get(type) || []).forEach((fn) => fn(ev));
}
async function flush(rounds = 12) {
  for (let i = 0; i < rounds; i++) await new Promise((r) => setImmediate(r));
}
function pumpFrames(n) {
  for (let i = 0; i < n; i++) {
    clock += 1000 / 60;
    const queue = rafQueue.splice(0, rafQueue.length);
    queue.forEach((fn) => fn(clock));
  }
}

/* ---------- run the page ---------- */

(async () => {
  for (const s of scripts) {
    try {
      // eslint-disable-next-line no-new-func
      new Function(s.code)();
    } catch (err) {
      console.error(`FAIL: threw while evaluating ${s.label}:`, err);
      process.exit(1);
    }
  }
  await flush();
  // Boot (wasm instantiate + art decode) can take a variable amount of time
  // under load — wait up to 3s of wall clock for the page to report readiness.
  const bootDeadline = Date.now() + 3000;
  while (!element("status").textContent && Date.now() < bootDeadline) await flush(4);
  await flush(2);

  console.log(`\ntesting ${target}`);
  const status = element("status").textContent;
  const singleFile = html.includes("__WASM__");
  const isFlappy = html.includes("Copper Canyon");
  const isSnake = html.includes("Apple Orchard");
  const isMinecraft = html.includes("16-BIT MINING");
  check(status.includes("SVG art loaded"), `status reports art loaded (got: "${status}")`);
  if (singleFile) {
    check(status.includes("embedded WebAssembly"), "single-file build uses the embedded wasm binary");
    check(!html.includes("cdn.jsdelivr.net"), "single-file build has no CDN dependency");
    check(!/<script[^>]+src=/.test(html), "single-file build has no external scripts");
    check(!/<link[^>]+rel="stylesheet"/.test(html), "single-file build has no external stylesheet");
    const imgSrcs = [...html.matchAll(/<img[^>]+src="([^"]*)"/g)].map((m) => m[1]);
    check(
      !/url\(data:image/.test(html) && imgSrcs.length === 0,
      "single file carries no SVG data-URIs in markup or styles (titles come from wasm)",
    );
  } else {
    check(status.includes("precompiled WebAssembly"), "dev build loads src/game.wasm");
  }
  check(element("overlay-title").textContent.length > 0, "welcome overlay is shown after boot");
  check(drawCalls > 0, "initial frame was rendered");
  check(
    String(element("title-img").src || "").startsWith("data:image/svg+xml"),
    "pixel title decoded from wasm art and assigned at boot",
  );

  // Start the game and run frames.
  element("start-button").dispatch("click", {});
  await flush(2);
  check(element("overlay").classList.contains("hidden"), "overlay hides when the game starts");

  const before = drawCalls;
  pumpFrames(30);
  check(drawCalls > before, "animation loop renders frames");

  if (isSnake) {
    // With no steering the snake runs straight into the hedge (~3.2s), then space restarts.
    pumpFrames(240);
    check(!element("overlay").classList.contains("hidden"), "game-over overlay appears on death");
    const overTitle = element("overlay-title").textContent;
    check(overTitle.length > 0, `game-over title shown ("${overTitle}")`);
    dispatchWindow("keydown", { key: " ", preventDefault() {} });
    await flush(2);
    check(element("overlay").classList.contains("hidden"), "space restarts after game over");
  } else if (isFlappy) {
    // With no flaps the bird hits the floor within a second; then space restarts.
    pumpFrames(30);
    check(!element("overlay").classList.contains("hidden"), "game-over overlay appears on death");
    const overTitle = element("overlay-title").textContent;
    check(overTitle.length > 0, `game-over title shown ("${overTitle}")`);
    dispatchWindow("keydown", { key: " ", preventDefault() {} });
    await flush(2);
    check(element("overlay").classList.contains("hidden"), "space restarts after game over");
  } else if (isMinecraft) {
    // Open the crafting bench, pick a recipe, close it — then walk and swing.
    dispatchWindow("keydown", { key: "c", preventDefault() {} });
    check(!element("craft").classList.contains("hidden"), "c opens the crafting bench");
    dispatchWindow("keydown", { key: "ArrowDown", preventDefault() {} });
    dispatchWindow("keydown", { key: "Enter", preventDefault() {} });
    dispatchWindow("keydown", { key: "c", preventDefault() {} });
    check(element("craft").classList.contains("hidden"), "c closes the crafting bench");
    dispatchWindow("keydown", { key: "ArrowRight", preventDefault() {} });
    pumpFrames(60);
    dispatchWindow("keyup", { key: "ArrowRight", preventDefault() {} });
    dispatchWindow("keydown", { key: " ", preventDefault() {} });
    pumpFrames(10);
    dispatchWindow("keyup", { key: " ", preventDefault() {} });
    dispatchWindow("keydown", { key: "e", preventDefault() {} });
    check(true, "crafting, movement and swing run without throwing");
  } else {
    // Hold right for a second of game time, then jump.
    dispatchWindow("keydown", { key: "ArrowRight", preventDefault() {} });
    pumpFrames(60);
    dispatchWindow("keyup", { key: "ArrowRight", preventDefault() {} });
    dispatchWindow("keydown", { key: " ", preventDefault() {} });
    pumpFrames(10);
    dispatchWindow("keyup", { key: " ", preventDefault() {} });
    pumpFrames(10);
    check(true, "input handlers run without throwing");
  }

  // Drive the wasm module directly.
  let api;
  const b64 = global.window.__WASM__;
  if (b64) {
    const { instance } = await WebAssembly.instantiate(Buffer.from(b64, "base64"), {});
    api = instance.exports;
  } else {
    const wasmPath = path.join(dir, "src", "game.wasm");
    const { instance } = await WebAssembly.instantiate(fs.readFileSync(wasmPath), {});
    api = instance.exports;
  }
  api.reset();
  if (typeof api.jump === "function") {
    // platformer physics
    api.set_input(0, 1);
    api.update(1 / 60);
    check(api.get_vx() > 0, "wasm: pressing right builds velocity");
    const y0 = api.get_y();
    api.jump();
    api.update(1 / 60);
    check(api.get_y() < y0, "wasm: jump moves the player up");
    api.land(400);
    check(api.is_grounded() === 1 && api.get_y() === 400, "wasm: landing snaps to the platform");
  } else if (typeof api.turn === "function") {
    // snake rules
    check(api.is_alive() === 1 && api.get_length() === 3, "wasm: reset starts alive with length 3");
    check(api.get_segment(0) === (4 | (7 << 8)), "wasm: tail starts at (4,7)");
    api.update(0.16);
    check(api.get_segment(2) === (7 | (7 << 8)), "wasm: one tick moves the head to (7,7)");
    api.turn(3); // reverse of the initial rightward heading → rejected
    api.update(0.16);
    check(api.get_segment(2) === (8 | (7 << 8)), "wasm: 180-degree reversal rejected");
    api.reset();
    let run = 0;
    while (api.is_alive() === 1 && run < 40) { api.update(0.16); run++; }
    check(api.is_alive() === 0, `wasm: running into the hedge is fatal (${run} ticks)`);
  } else if (typeof api.swing === "function") {
    // minecraft / minicraft survival
    check(api.is_alive() === 1 && api.get_hp() === 10, "wasm: reset starts alive with 10 hp");
    check(api.get_tile(64, 64) === 2, "wasm: spawn clearing is grass");
    check(api.get_tile(0, 0) === 0, "wasm: the map edge is water");
    api.set_input(1, 0, 0, 0);
    for (let i = 0; i < 60; i++) api.update(1 / 60);
    api.set_input(0, 0, 0, 0);
    check(api.get_dir() === 1, "wasm: walking left faces left");
    // find a tree near spawn and chop it down with bare hands
    let tx = -1, ty = -1;
    outer: for (let r = 1; r < 40; r++) {
      for (let dy = -r; dy <= r; dy++) {
        for (let dx = -r; dx <= r; dx++) {
          if (Math.max(Math.abs(dx), Math.abs(dy)) !== r) continue;
          const x = 64 + dx, y = 64 + dy;
          if (x < 1 || y < 1 || x > 126 || y > 126) continue;
          if (api.get_tile(x, y) === 4) { tx = x; ty = y; break outer; }
        }
      }
    }
    check(tx > 0, "wasm: a tree grows near spawn");
    const f32 = new Float32Array(api.memory.buffer);
    f32[16388 / 4] = tx * 8 - 4;      // stand west of the tree
    f32[16392 / 4] = ty * 8 + 4;
    new Int32Array(api.memory.buffer)[16396 / 4] = 3; // face right
    for (let k = 0; k < 5; k++) {
      api.swing();
      for (let i = 0; i < 20; i++) api.update(1 / 60);
    }
    check(api.get_tile(tx, ty) === 2 && api.get_inv(0) === 5,
      "wasm: bare hands fell a tree in five hits (5 wood)");
    check(api.get_score() > 0, "wasm: survival time counts up");
  } else {
    // flappy physics
    check(api.is_dead() === 0, "wasm: reset starts alive");
    api.flap();
    check(api.get_vy() < 0, "wasm: flap gives upward velocity");
    const pipe0 = api.get_pipe_x(0);
    for (let i = 0; i < 60; i++) api.update(1 / 60);
    check(api.get_pipe_x(0) < pipe0, "wasm: pipes scroll left");
    check(api.get_scroll() > 0, "wasm: background scroll accumulates");
    api.reset();
    let fall = 0;
    while (api.is_dead() === 0 && fall < 600) { api.update(1 / 60); fall++; }
    check(api.is_dead() === 1, `wasm: bird dies without flapping (${fall} frames)`);
    check(Math.abs(api.get_y() - 438) < 1e-3, "wasm: bird rests on the ground");
  }

  if (failures.length) {
    if (pageErrors.length) {
      console.error("\npage errors:");
      pageErrors.forEach((e) => console.error("  " + e.split("\n")[0]));
    }
    console.error(`\n${failures.length} check(s) failed`);
    process.exit(1);
  }
  console.log("\nall checks passed");
})().catch((err) => {
  console.error("FAIL: unhandled error:", err);
  process.exit(1);
});

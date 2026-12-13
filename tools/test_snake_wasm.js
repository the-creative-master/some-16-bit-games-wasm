#!/usr/bin/env node
/** Behaviour test for snake/src/game.wasm (plain Node, no dependencies). */
"use strict";

const fs = require("fs");
const path = require("path");

const wasmPath = path.join(__dirname, "..", "snake", "src", "game.wasm");
const COLS = 28;
const ROWS = 15;

(async () => {
  const { instance } = await WebAssembly.instantiate(fs.readFileSync(wasmPath), {});
  const api = instance.exports;
  const mem = new Uint8Array(api.memory.buffer);
  const view = new DataView(mem.buffer);
  let failed = 0;
  const check = (c, m) => {
    if (c) console.log("  ok " + m);
    else { console.log("  FAIL " + m); failed++; }
  };
  const packed = (x, y) => x | (y << 8);
  const seg = (i) => api.get_segment(i);
  const head = () => seg(api.get_length() - 1);

  console.log("testing snake/src/game.wasm");

  /* ---- reset state ---- */
  api.reset();
  check(api.is_alive() === 1, "reset starts alive");
  check(api.get_score() === 0, "reset score 0");
  check(api.get_length() === 3, "starts with length 3");
  check(api.get_dir() === 1, "starts heading right");
  check(seg(0) === packed(4, 7) && seg(1) === packed(5, 7) && seg(2) === packed(6, 7),
    "body starts at (4,7) (5,7) (6,7)");
  let food = api.get_food();
  let fx = food & 255, fy = (food >> 8) & 255;
  check(fx >= 0 && fx < COLS && fy >= 0 && fy < ROWS, `food inside board (${fx},${fy})`);
  let onSnake = false;
  for (let i = 0; i < api.get_length(); i++) if (seg(i) === food) onSnake = true;
  check(!onSnake, "food is not on the snake");

  /* ---- stepping ---- */
  api.update(0.16);
  const ateFirst = api.get_length() === 4;
  check(head() === packed(7, 7), "one tick moves the head to (7,7)");
  check(api.get_length() === (ateFirst ? 4 : 3),
    ateFirst ? "ate the apple at (7,7) and grew" : "length unchanged when not eating");

  /* ---- direction rules ---- */
  api.turn(3); // left = reverse of right → must be rejected
  api.update(0.16);
  check(head() === packed(8, 7), "180-degree reversal is rejected");
  api.turn(0); // up
  api.update(0.16);
  check(head() === packed(8, 6), "turning up moves the head up");
  api.turn(2); // down = reverse of up → rejected
  api.update(0.16);
  check(head() === packed(8, 5), "reversal rejected again on the new axis");

  /* ---- wall death ---- */
  api.reset();
  for (let i = 0; i < 30 && api.is_alive(); i++) api.update(0.16);
  check(api.is_alive() === 0, "running into the hedge is fatal");
  const wh = head();
  const whx = wh & 255, why = (wh >> 8) & 255;
  check(whx === 0 || whx === COLS - 1 || why === 0 || why === ROWS - 1,
    `death happens at the wall (${whx},${why})`);
  api.turn(0);
  const before = head();
  api.update(1);
  check(head() === before, "ticks are ignored after death");

  /* ---- self collision (memory pokes for a controlled setup) ---- */
  function pokeSnake(cells, dirVal, foodCell) {
    api.reset();
    for (let i = 0; i < cells.length; i++) view.setInt32(i * 4, packed(cells[i][0], cells[i][1]), true);
    view.setInt32(1680, 0, true);            // START
    view.setInt32(1684, cells.length - 1, true); // END
    view.setInt32(1688, cells.length, true);  // COUNT
    view.setInt32(1692, dirVal, true);        // DIR
    view.setInt32(1696, dirVal, true);        // PENDING
    view.setInt32(1700, foodCell, true);      // FOOD
    view.setInt32(1708, 1, true);             // ALIVE
    view.setInt32(1712, 0, true);             // WON
    view.setFloat32(1716, 0, true);           // ACC
  }
  // head at (6,7) heading right into its own body (tail .. head: 10..6)
  pokeSnake([[10,7],[9,7],[8,7],[7,7],[6,7]], 1, packed(1, 1));
  api.update(0.16);
  check(api.is_alive() === 0, "running into your own body is fatal");
  // heading right into the tail cell, which vacates this tick → survives
  pokeSnake([[8,7],[6,7],[7,7]], 1, packed(1, 1));
  api.update(0.16);
  check(api.is_alive() === 1, "chasing your own tail (vacating cell) survives");
  check(head() === packed(8, 7), "head took the tail's cell");

  /* ---- deterministic BFS bot must survive and eat ---- */
  api.reset();
  let ticks = 0;
  // dt must stay <= the fastest tick interval (0.07s) so every update() takes
  // at most one step and the bot gets to decide before each move.
  const maxTicks = 6000;
  while (api.is_alive() && ticks < maxTicks) {
    food = api.get_food();
    fx = food & 255;
    fy = (food >> 8) & 255;
    const hx = head() & 255, hy = (head() >> 8) & 255;
    const bodySet = new Set();
    const len = api.get_length();
    for (let i = 0; i < len - 1; i++) {
      const c = seg(i); // tail vacates, so skip it
      bodySet.add(((c >> 8) & 255) * COLS + (c & 255));
    }
    // BFS from head to food over free cells
    const prev = new Int32Array(COLS * ROWS).fill(-1);
    const startIdx = hy * COLS + hx;
    prev[startIdx] = startIdx;
    const queue = [startIdx];
    let qi = 0;
    const foodIdx = fy * COLS + fx;
    while (qi < queue.length && prev[foodIdx] === -1) {
      const cur = queue[qi++];
      const cx = cur % COLS, cy = (cur / COLS) | 0;
      for (const [dx, dy] of [[0,-1],[1,0],[0,1],[-1,0]]) {
        const nx = cx + dx, ny = cy + dy;
        if (nx < 0 || nx >= COLS || ny < 0 || ny >= ROWS) continue;
        const ni = ny * COLS + nx;
        if (prev[ni] !== -1) continue;
        if (bodySet.has(ni) && ni !== foodIdx) continue;
        prev[ni] = cur;
        queue.push(ni);
      }
    }
    let nextDir = -1;
    if (prev[foodIdx] !== -1) {
      // walk back from food to the first step after the head
      let step = foodIdx;
      while (prev[step] !== startIdx) step = prev[step];
      const dx = (step % COLS) - hx, dy = ((step / COLS) | 0) - hy;
      nextDir = dx === 1 ? 1 : dx === -1 ? 3 : dy === 1 ? 2 : 0;
    } else {
      // trapped: take any safe neighbour
      for (const [d, dx, dy] of [[0,0,-1],[1,1,0],[2,0,1],[3,-1,0]]) {
        const nx = hx + dx, ny = hy + dy;
        if (nx < 0 || nx >= COLS || ny < 0 || ny >= ROWS) continue;
        if (bodySet.has(ny * COLS + nx)) continue;
        nextDir = d;
        break;
      }
    }
    if (nextDir >= 0) api.turn(nextDir);
    api.update(0.07);
    ticks++;
  }
  // A greedy BFS bot plays a long, tasty run but eventually self-traps —
  // the core flags that correctly (deterministic: ~2000 ticks, 68 apples).
  check(ticks >= 1000, `BFS bot played a long run (${ticks} ticks)`);
  check(api.get_score() >= 300, `BFS bot ate apples (score ${api.get_score()} >= 300)`);
  check(api.get_length() >= 20, `BFS bot grew (length ${api.get_length()} >= 20)`);

  if (failed) { console.error(failed + " check(s) failed"); process.exit(1); }
  console.log("all checks passed");
})().catch((e) => { console.error(e); process.exit(1); });

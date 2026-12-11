#!/usr/bin/env node
/**
 * Behaviour tests for the Minecraft (Minicraft-style) WAT core.
 *
 * Memory map (byte offsets in linear memory):
 *   0..16383      world: 128*128 tile ids (0 water 1 sand 2 grass 3 dirt 4 tree 5 stone)
 *   16384         seed (reserved)      16388/16392 px/py (f32)
 *   16396 dir     16400 hp             16404 wood  16408 rock  16412 apple
 *   16416 axe     16420 pick           16424 sword 16428 sel (0 hand 1 axe 2 pick 3 sword)
 *   16432 time    16436 elapsed (f32)  16440 swing-cd 16444 hurt-cd (f32)
 *   16448 bx      16452 by  16456 bhp   16460 spawn-t 16464 despawn-t (f32)
 *   16468 result  16512 mobs: 6 * (f32 x, f32 y, i32 hp, f32 hurt-cd)
 *   20480         embedded art directory (i32 ptr,len per asset)
 *
 * Usage: node tools/test_minecraft_wasm.js
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const wasmPath = path.join(ROOT, "minecraft", "src", "game.wasm");

const failures = [];
function check(cond, msg) {
  if (cond) console.log(`  ok  ${msg}`);
  else {
    console.log(`  FAIL ${msg}`);
    failures.push(msg);
  }
}

(async () => {
  const { instance } = await WebAssembly.instantiate(fs.readFileSync(wasmPath), {});
  const api = instance.exports;
  const I32 = () => new Int32Array(api.memory.buffer);
  const F32 = () => new Float32Array(api.memory.buffer);
  const pokeI = (addr, v) => { I32()[addr >> 2] = v; };
  const pokeF = (addr, v) => { F32()[addr >> 2] = v; };

  function findTile(id, fromX = 64, fromY = 64, maxR = 60) {
    for (let r = 1; r < maxR; r++) {
      for (let dy = -r; dy <= r; dy++) {
        for (let dx = -r; dx <= r; dx++) {
          if (Math.max(Math.abs(dx), Math.abs(dy)) !== r) continue;
          const x = fromX + dx, y = fromY + dy;
          if (x < 1 || y < 1 || x > 126 || y > 126) continue;
          if (api.get_tile(x, y) === id) return [x, y];
        }
      }
    }
    return null;
  }
  const faceTile = (tx, ty) => {
    // stand next to (tx,ty) on the given side and face it: left of it, facing right
    pokeF(16388, (tx - 1) * 8 + 4);
    pokeF(16392, ty * 8 + 4);
    pokeI(16396, 3);
  };
  const swingClear = () => { // burn the0.22s swing cooldown
    for (let i = 0; i < 20; i++) api.update(1 / 60);
  };

  console.log("testing minecraft/src/game.wasm");

  /* ---------- reset & world ---------- */
  api.reset();
  check(api.get_hp() === 10 && api.is_alive() === 1, "reset starts alive with 10 hp");
  check(api.get_inv(0) === 0 && api.get_inv(1) === 0 && api.get_inv(2) === 0, "reset inventory is empty");
  check(api.get_tool(0) === 0 && api.get_tool(1) === 0 && api.get_tool(2) === 0, "reset has no tools");
  check(api.get_sel() === 0, "reset selects bare hands");
  check(api.get_score() === 0 && api.is_night() === 0, "reset starts at day zero");

  check(api.get_tile(0, 0) === 0 && api.get_tile(64, 0) === 0 && api.get_tile(127, 127) === 0,
    "map edges are water");
  let clearing = true;
  for (let y = 61; y <= 67; y++) for (let x = 61; x <= 67; x++)
    if (api.get_tile(x, y) !== 2) clearing = false;
  check(clearing, "spawn clearing is grass");
  check(api.get_tile(-1, 64) === 0 && api.get_tile(128, 64) === 0, "out-of-bounds reads as water");

  const counts = {};
  for (let y = 0; y < 128; y++) for (let x = 0; x < 128; x++) {
    const t = api.get_tile(x, y);
    counts[t] = (counts[t] || 0) + 1;
  }
  check(counts[0] >= 1500 && counts[0] <= 4000, `water in range (${counts[0]})`);
  check(counts[1] >= 800, `sand ring present (${counts[1]})`);
  check(counts[2] >= 4000, `grass dominates (${counts[2]})`);
  check(counts[4] >= 500, `trees scattered (${counts[4]})`);
  check(counts[5] >= 800, `stone deposits present (${counts[5]})`);

  api.reset();
  let h = 0;
  for (let y = 0; y < 128; y += 7) for (let x = 0; x < 128; x += 7)
    h = (h * 31 + api.get_tile(x, y)) | 0;
  api.reset();
  let h2 = 0;
  for (let y = 0; y < 128; y += 7) for (let x = 0; x < 128; x += 7)
    h2 = (h2 * 31 + api.get_tile(x, y)) | 0;
  check(h === h2, "world generation is deterministic");

  /* ---------- movement ---------- */
  api.reset();
  const x0 = api.get_px();
  api.set_input(0, 1, 0, 0);
  for (let i = 0; i < 120; i++) api.update(1 / 60); //2 seconds
  api.set_input(0, 0, 0, 0);
  check(Math.abs(api.get_px() - x0 - 80) < 1.5, `right walk covers 80px (${(api.get_px() - x0).toFixed(1)})`);
  check(api.get_dir() === 3, "walking right faces right");

  // walk north from the sandy rim toward the water and confirm collision stops us
  pokeF(16388, 516);
  pokeF(16392, 28);
  api.set_input(0, 0, 1, 0);
  for (let i = 0; i < 240; i++) api.update(1 / 60);
  api.set_input(0, 0, 0, 0);
  check(api.get_py() < 20 && api.get_py() > 7,
    `collision stops the player at the water (${api.get_py().toFixed(1)})`);
  check(api.get_tile(64, 1) === 1 || api.get_tile(64, 1) === 0, "the water is still there");

  /* ---------- punching trees ---------- */
  const tree = findTile(4);
  check(Boolean(tree), `found a tree to punch (${tree})`);
  api.reset();
  faceTile(tree[0], tree[1]);
  let res = [];
  for (let k = 0; k < 5; k++) { res.push(api.swing()); swingClear(); }
  check(res.join(",") === "1,1,1,1,2", `hand chops a tree in5 hits (${res.join(",")})`);
  check(api.get_inv(0) === 5, `wood drops per hit (${api.get_inv(0)})`);
  check(api.get_tile(tree[0], tree[1]) === 2, "chopped tree becomes grass");

  api.reset();
  faceTile(tree[0], tree[1]);
  pokeI(16416, 1); pokeI(16428, 1); // own axe, select it
  res = [];
  for (let k = 0; k < 3; k++) { res.push(api.swing()); swingClear(); }
  check(res.join(",") === "1,1,2", `axe fells a tree in3 hits (${res.join(",")})`);
  check(api.get_inv(0) === 3, `axe yields less wood per tree (${api.get_inv(0)})`);
  check(api.get_tile(tree[0], tree[1]) === 2, "axed tree becomes grass");

  api.reset();
  faceTile(tree[0], tree[1]);
  pokeI(16424, 1); pokeI(16428, 3); // own sword, select it
  check(api.swing() === 4, "swords cannot chop (wrong tool)");
  swingClear();
  pokeI(16428, 0);

  /* ---------- stone needs a pickaxe ---------- */
  const stone = findTile(5);
  check(Boolean(stone), `found stone to mine (${stone})`);
  api.reset();
  faceTile(stone[0], stone[1]);
  check(api.swing() === 3, "bare hands cannot mine stone (need pickaxe)");
  swingClear();

  pokeI(16420, 1); pokeI(16428, 2); // wooden pick, selected
  res = [];
  for (let k = 0; k < 3; k++) { res.push(api.swing()); swingClear(); }
  check(res.join(",") === "1,1,2", `wooden pick mines stone in3 hits (${res.join(",")})`);
  check(api.get_inv(1) === 3, `rock drops per hit (${api.get_inv(1)})`);
  check(api.get_tile(stone[0], stone[1]) === 3, "mined stone becomes dirt");

  api.reset();
  faceTile(stone[0], stone[1]);
  pokeI(16420, 2); pokeI(16428, 2); // stone pick, selected
  res = [];
  for (let k = 0; k < 2; k++) { res.push(api.swing()); swingClear(); }
  check(res.join(",") === "1,2", `stone pick mines in2 hits (${res.join(",")})`);

  /* ---------- grass paths ---------- */
  api.reset();
  const grass = findTile(2, 70, 64);
  faceTile(grass[0], grass[1]);
  check(api.swing() === 1 && api.get_tile(grass[0], grass[1]) === 3, "digging grass makes a dirt path");
  swingClear();
  const grass2 = findTile(2, 70, 64);
  faceTile(grass2[0], grass2[1]);
  pokeI(16424, 1); pokeI(16428, 3);
  check(api.swing() === 4, "swords cannot dig grass");

  /* ---------- crafting ---------- */
  api.reset();
  check(api.craft(0) === 0, "cannot afford an axe with no wood");
  pokeI(16404, 5);
  check(api.craft(0) === 1 && api.get_tool(0) === 1 && api.get_inv(0) === 0, "5 wood crafts a wood axe");
  check(api.craft(0) === 2, "already own a wood axe");
  pokeI(16404, 5);
  check(api.craft(1) === 1 && api.get_tool(1) === 1, "5 wood crafts a wood pickaxe");
  pokeI(16404, 5);
  check(api.craft(2) === 1 && api.get_tool(2) === 1, "5 wood crafts a wood sword");
  pokeI(16404, 5); pokeI(16408, 5);
  check(api.craft(3) === 1 && api.get_tool(1) === 2, "5 wood + 5 rock crafts a stone pickaxe");
  check(api.craft(3) === 2, "already own a stone pickaxe");
  pokeI(16404, 5); pokeI(16408, 5);
  check(api.craft(4) === 1 && api.get_tool(2) === 2, "5 wood + 5 rock crafts a stone sword");
  check(api.craft(99) === 0, "unknown recipe rejected");

  /* ---------- eating ---------- */
  api.reset();
  check(api.use() === 2, "full hp refuses food");
  pokeI(16400, 5);
  check(api.use() === 0, "no apples, no snack");
  pokeI(16412, 3);
  check(api.use() === 1 && api.get_hp() === 7 && api.get_inv(2) === 2, "apple heals2 hp");
  pokeI(16400, 8);
  check(api.use() === 1 && api.get_hp() === 10, "healing clamps at max hp");
  pokeI(16400, 9);
  check(api.use() === 2, "one heart from full refuses food");

  /* ---------- hotbar selection ---------- */
  api.reset();
  api.select(2);
  check(api.get_sel() === 2, "selecting slot2 works");
  api.select(9);
  check(api.get_sel() === 2, "invalid slots are ignored");

  /* ---------- clock ---------- */
  api.reset();
  for (let i = 0; i < 60 * 59; i++) api.update(1 / 60);
  check(api.is_night() === 0, "still day after59s");
  for (let i = 0; i < 60 * 2; i++) api.update(1 / 60);
  check(api.is_night() === 1, "night falls after60s");
  check(api.get_score() > 60, `score counts survival seconds (${api.get_score().toFixed(0)})`);
  pokeF(16432, 119.9);
  for (let i = 0; i < 12; i++) api.update(1 / 60);
  check(api.get_time() < 5, "the clock wraps at120s");

  /* ---------- zombies ---------- */
  api.reset();
  pokeF(16432, 61); // night
  for (let i = 0; i < 600; i++) api.update(1 / 60); //10s of night
  const spawned = api.get_mob_count();
  check(spawned >= 1 && spawned <= 5, `zombies spawn at night (${spawned})`);

  // chase: park a zombie on dry land ~8 tiles east of the player and watch it close in
  api.reset();
  let chaseX = -1;
  const ptx = Math.floor(api.get_px() / 8), pty = Math.floor(api.get_py() / 8);
  for (let d = 8; d < 14 && chaseX < 0; d++) {
    const t = api.get_tile(ptx + d, pty);
    if (t !== 0 && t !== 4 && t !== 5) chaseX = (ptx + d) * 8 + 4;
  }
  check(chaseX > 0, "found dry land for the chase test");
  pokeI(16512 + 8, 4); // mob0 hp
  pokeF(16512, chaseX);
  pokeF(16512 + 4, api.get_py());
  const mx0 = api.get_mob_x(0);
  for (let i = 0; i < 60; i++) api.update(1 / 60);
  check(api.get_mob_x(0) < mx0, `zombie walks toward the player (${mx0.toFixed(0)} -> ${api.get_mob_x(0).toFixed(0)})`);

  // contact damage + cooldown
  api.reset();
  pokeI(16512 + 8, 4);
  pokeF(16512, api.get_px());
  pokeF(16512 + 4, api.get_py());
  api.update(1 / 60);
  check(api.get_hp() === 9, "zombie contact costs1 hp");
  for (let i = 0; i < 30; i++) api.update(1 / 60);
  check(api.get_hp() === 9, "hurt cooldown prevents rapid damage");

  // kill it with a sword (re-aim before every swing: the zombie moves)
  pokeI(16424, 1); pokeI(16428, 3);
  let swings = 0;
  while (api.get_mob_hp(0) > 0 && swings < 8) {
    pokeF(16388, api.get_mob_x(0) - 7);
    pokeF(16392, api.get_mob_y(0));
    pokeI(16396, 3);
    api.swing(); swings++;
    swingClear();
  }
  check(api.get_mob_hp(0) <= 0 && swings === 2, `stone-free wood sword slays a zombie in2 hits (${swings})`);

  // daylight despawns stragglers
  pokeF(16432, 10); // day
  pokeI(16512 + 8, 4); // fresh zombie
  pokeF(16512, api.get_px() + 40);
  pokeF(16512 + 4, api.get_py());
  check(api.get_mob_count() === 1, "a straggler remains at dawn");
  pokeF(16464, 0); // despawn timer due
  api.update(1 / 60);
  check(api.get_mob_count() === 0, "daylight despawns zombies");

  /* ---------- death ---------- */
  api.reset();
  pokeI(16400, 1);
  pokeI(16512 + 8, 4);
  pokeF(16512, api.get_px());
  pokeF(16512 + 4, api.get_py());
  api.update(1 / 60);
  check(api.get_hp() === 0 && api.is_alive() === 0, "last heart gone means dead");
  const frozen = api.get_score();
  for (let i = 0; i < 60; i++) api.update(1 / 60);
  check(api.get_score() === frozen, "the clock stops when you die");

  /* ---------- embedded art ---------- */
  const ptr = api.get_asset_ptr(0);
  const len = api.get_asset_len(0);
  check(ptr >= 20480 && len > 100, `grass art lives above the world (ptr=${ptr}, len=${len})`);
  const head = String.fromCharCode(...new Uint8Array(api.memory.buffer, ptr, 4));
  check(head === "<svg", `grass asset bytes start with <svg (${head})`);
  const tlen = api.get_asset_len(13);
  check(tlen > 1000, `pixel title embedded (${tlen} bytes)`);
  const lastPtr = api.get_asset_ptr(13), lastLen = api.get_asset_len(13);
  check(lastPtr + lastLen <= 65536, "art fits in one memory page");

  if (failures.length) {
    console.error(`\n${failures.length} check(s) failed`);
    process.exit(1);
  }
  console.log("\nall checks passed");
})().catch((err) => {
  console.error("FAIL: unhandled error:", err);
  process.exit(1);
});

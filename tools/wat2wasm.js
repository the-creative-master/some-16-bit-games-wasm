#!/usr/bin/env node
/**
 * Compile a .wat file to a sibling .wasm using the wabt npm package.
 *
 * Usage:
 *   npm install            # once, installs wabt
 *   node tools/wat2wasm.js flappy/src/game.wat
 */
"use strict";

const fs = require("fs");
const path = require("path");

const file = process.argv[2];
if (!file || !file.endsWith(".wat")) {
  console.error("usage: node tools/wat2wasm.js <file.wat>");
  process.exit(1);
}

(async () => {
  const wabt = await require("wabt")();
  const out = file.replace(/\.wat$/, ".wasm");
  const mod = wabt.parseWat(file, fs.readFileSync(file, "utf8"), {});
  mod.validate();
  const { buffer } = mod.toBinary({ log: false, write_debug_names: false });
  fs.writeFileSync(out, Buffer.from(buffer));
  console.log(`wrote ${path.normalize(out)} (${buffer.length} bytes)`);
})().catch((err) => {
  console.error(err);
  process.exit(1);
});

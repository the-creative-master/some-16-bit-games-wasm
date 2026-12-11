# 16-Bit WASM Games

Four hand-built 16-bit-style browser games, each with a physics core written in **WebAssembly Text Format (WAT)** and original, hand-coded SVG artwork.

| Game | Play (single file) | WebAssembly core |
| --- | --- | --- |
| **WebPlatformer** — *Greenlight Valley* | [`WebPlatformer.html`](WebPlatformer.html) | run/jump physics, platform landing |
| **Flappy Flyer** — *Copper Canyon* | [`FlappyFlyer.html`](FlappyFlyer.html) | flap impulse, pipe scrolling, gap RNG, collision |
| **Snake** — *Apple Orchard* | [`Snake.html`](Snake.html) | grid movement, ring-buffer body, food RNG, collision |
| **Minecraft** — *Block Island* | [`Minecraft.html`](Minecraft.html) | top-down world gen, mining/crafting, zombie AI, day-night clock |

## Play

**Easiest way:** grab any of the four HTML files and double-click it. Each is a fully self-contained build — HTML, CSS, JavaScript and the WebAssembly binary, with **all SVG artwork packed inside that binary** — so it runs offline straight from `file://`. No web server, no network access, no build step.

For development, serve the repository root with any static HTTP server and open `index.html` (platformer), `flappy/index.html` (Flappy Flyer), `snake/index.html` (Snake) or `minecraft/index.html` (Minecraft). Each game instantiates its precompiled `.wasm` binary and reads its SVG art straight out of the module's linear memory; if the binary cannot be loaded, it falls back to compiling the `.wat` in the browser with WABT (the WAT carries the art too).

No Node.js build step is required to play either version. The multi-file versions need a local web server because browsers generally block `fetch()` from `file://` pages.

## Controls

### WebPlatformer

| Action | Keyboard |
| --- | --- |
| Move left | A / ← |
| Move right | D / → |
| Jump | Space / W / ↑ |
| Start / restart | Enter or the on-screen button |

### Flappy Flyer

| Action | Keyboard / pointer |
| --- | --- |
| Flap | Space / W / ↑, click or tap the canvas |
| Start / restart | Enter / Space or the on-screen button |

### Snake

| Action | Keyboard / pointer |
| --- | --- |
| Steer | W / A / S / D or ← ↑ ↓ → (swipe on touch) |
| Start / restart | Enter / Space, an arrow key, or the on-screen button |

### Minecraft (Minicraft-style)

| Action | Keyboard / pointer |
| --- | --- |
| Move | W / A / S / D or ← ↑ ↓ → |
| Swing tool / chop / mine | Space or click the canvas |
| Eat an apple | E |
| Open crafting bench | C, then ↑ ↓ + Enter (C / Esc closes) |
| Equip tool (hand / axe / pick / sword) | 1 / 2 / 3 / 4 |
| Start / restart | Enter / Space or the on-screen button |

## Artwork

All game visuals are hand-authored SVG files:

- `assets/player.svg` — pixel-style adventurer.
- `assets/coin.svg` — animated collectible coin.
- `assets/tiles.svg` — repeating grass-and-soil platform tile (also the flappy ground).
- `assets/background.svg` — layered valley scenery, clouds, and sun (also the flappy sky).
- `assets/flag.svg` — level finish marker.
- `flappy/assets/bird.svg` — chunky 16-bit bird.
- `flappy/assets/pipe.svg` — capped pipe segment; the game draws it flipped for the upper pipe so the cap always meets the gap.
- `snake/assets/segment.svg`, `snake/assets/head.svg` — snake body and rotating head.
- `snake/assets/apple.svg` — the collectible apple.
- `minecraft/assets/*.svg` — 8×8 island tiles (grass, dirt, sand, water, tree, stone), steve, zombie, axe, pickaxe, sword, apple and a 6×6 heart, rendered at an extra-low 192×108 for maximum chunkiness.
- `assets/title-greenlight-valley.svg`, `flappy/assets/title-copper-canyon.svg`, `snake/assets/title-apple-orchard.svg` — pixel-art level titles (generated with `tools/pixel_text.py`).
- `assets/menu-title.svg` — pixel-art title on the game-select menu.

`tools/embed_assets.py` packs every gameplay SVG (and its title) into the game's `.wasm` binary as a raw `(data …)` segment behind an `(i32 ptr, len)` directory, declared by `;; asset <i> <name> <path>` manifest lines in each `game.wat`. At boot the page decodes those bytes out of the module's linear memory into image sources — the HTML carries no SVG data-URIs at all. No generated images, external sprite packs, or placeholder rectangles are used for the main game characters and objects.

## Architecture

- `WebPlatformer.html`, `FlappyFlyer.html`, `Snake.html`, `Minecraft.html` — generated single-file builds; open them directly to play. Each carries just its stylesheet, shell, script and base64 wasm — no separate art.
- `src/game.wasm` / `src/game.wat` / `src/game.c` — platformer physics module (binary, readable WAT, C reference).
- `flappy/src/game.wasm` / `.wat` / `.c` — Flappy Flyer core: bird physics, pipe table in linear memory, LCG gap RNG, collision and scoring.
- `snake/src/game.wasm` / `.wat` / `.c` — Snake core: ring-buffer body in linear memory, fixed-tick stepping, no-reversal turns, LCG food RNG, wall/self collision.
- `minecraft/src/game.wasm` / `.wat` — Minicraft-style survival core: 128×128 tile world in linear memory, tree/stone mining, tool crafting, zombie spawning & chase AI, day-night clock.
- `main.js`, `flappy/main.js`, `snake/main.js`, `minecraft/main.js` — decoding embedded art out of wasm memory, WAT fallback, input, rendering, camera/parallax, and game loops.
- `index.html`, `flappy/index.html`, `snake/index.html`, `minecraft/index.html` — game shells.
- `style.css` — shared 16-bit interface: dithered backdrop, CRT scanlines, hard-edged panels, pixel-font chrome.
- `tools/embed_assets.py` — packs each game's SVG art into its `.wasm` at a per-game base offset (4096, or 20480 for Minecraft's 128×128 world) — reads the `;; asset` manifest in the `.wat`, writes the `(data …)` segment, recompiles.
- `tools/build_single.py` — regenerates the single-file builds from the multi-file sources.
- `tools/wat2wasm.js` — compiles a `.wat` file to `.wasm` with the `wabt` npm package.
- `tools/smoke_test.js` — headless boot test for all eight targets (plain Node, no dependencies).
- `tools/test_flappy_wasm.js` — Flappy Flyer core behaviour test, including a bot that plays a deterministic 25-second run.
- `tools/test_snake_wasm.js` — Snake core behaviour test, including a deterministic BFS bot that chains together 68 apples before self-trapping.
- `tools/test_minecraft_wasm.js` — Minecraft core behaviour test (world gen, mining, crafting, zombies, death, embedded art).
- `tools/svg_preview.py` — rasterizes rect-only sprite SVGs to PNG for quick visual QA.
- `tools/pixel_text.py` — renders uppercase text as a 5×7 pixel-art SVG (made the menu title).

The games use their precompiled `.wasm` binaries by default, so they do not need to compile WAT at startup. WABT is loaded from jsDelivr only for the WAT fallback in the multi-file versions.

## Build the single-file versions

After changing any HTML, CSS, JS, SVG or WASM source, re-pack the art and regenerate the self-contained files:

```bash
python3 tools/embed_assets.py           # pack SVG art into all four .wasm binaries
python3 tools/build_single.py           # then regenerate the single files

python3 tools/embed_assets.py snake     # or just one game, each step
python3 tools/build_single.py snake
```

## Compile WAT → WASM

```bash
npm install                              # installs wabt (dev dependency)
node tools/wat2wasm.js flappy/src/game.wat
```

The `.wat` files are the source of truth for the shipped binaries: they contain the game logic *and* the embedded art data segment, so a plain `wat2wasm` compile produces the complete module. (The platformer's `src/game.c` remains as a C reference for the logic; a Clang build of it — `clang --target=wasm32 -O2 -nostdlib -fno-builtin -Wl,--no-entry -Wl,--export-memory -Wl,--strip-all -Wl,--allow-undefined -o src/game.wasm src/game.c` — would not carry the art, which is why the checked-in binary is built from the WAT.)

## Smoke test

Boot any target headlessly and verify art loading, WebAssembly startup, the game loop, input, game-over/restart and the physics modules:

```bash
npm test                                # everything below
node tools/smoke_test.js                # WebPlatformer.html
node tools/smoke_test.js FlappyFlyer.html
node tools/smoke_test.js Snake.html
node tools/smoke_test.js Minecraft.html
node tools/smoke_test.js index.html     # multi-file platformer
node tools/smoke_test.js flappy/index.html
node tools/smoke_test.js snake/index.html
node tools/smoke_test.js minecraft/index.html
node tools/test_flappy_wasm.js          # Flappy Flyer core alone
node tools/test_snake_wasm.js           # Snake core alone
node tools/test_minecraft_wasm.js       # Minecraft core alone
```

## Run locally

For example, with Python installed:

```bash
python tools/preview_server.py        # or: npm run preview
```

Then visit `http://localhost:8000` — the root opens a game menu (`games.html`) linking to all four games and their single-file builds. Plain `python -m http.server 8000` also works: the platformer sits at `/`, Flappy Flyer at `/flappy/`, Snake at `/snake/`, and Minecraft at `/minecraft/`.

You can also use any static hosting provider that serves the repository over HTTPS.

## License

Project code and assets are subject to the [ElkDives License](LICENSE.md). Third-party tools such as WABT remain under their own licenses.

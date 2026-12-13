;; Minecraft (Minicraft-style) — top-down survival core.
;; 128x128 island, 8px tiles. Punch trees for wood (per hit), stone needs a
;; pickaxe, 5-wood tools, zombies spawn at night. State lives in linear
;; memory below 16608; embedded art starts at 20480 (tools/embed_assets.py).
;;
;; asset 0 grass ../assets/grass.svg
;; asset 1 dirt ../assets/dirt.svg
;; asset 2 sand ../assets/sand.svg
;; asset 3 water ../assets/water.svg
;; asset 4 tree ../assets/tree.svg
;; asset 5 stone ../assets/stone.svg
;; asset 6 player ../assets/player.svg
;; asset 7 zombie ../assets/zombie.svg
;; asset 8 axe ../assets/axe.svg
;; asset 9 pick ../assets/pick.svg
;; asset 10 sword ../assets/sword.svg
;; asset 11 apple ../assets/apple.svg
;; asset 12 heart ../assets/heart.svg
;; asset 13 title ../assets/title-minecraft.svg

(module
  (memory (export "memory") 1)

  ;; ---- memory map ----
  ;; world 0..16383 (128*128 tile ids: 0 water 1 sand 2 grass 3 dirt 4 tree 5 stone)
  (global $SEED i32 (i32.const 16384))   ;; i32 world rng seed (reserved)
  (global $PX   i32 (i32.const 16388))   ;; f32 player x (px)
  (global $PY   i32 (i32.const 16392))   ;; f32 player y
  (global $DIR  i32 (i32.const 16396))   ;; i32 0 down 1 left 2 up 3 right
  (global $HP   i32 (i32.const 16400))   ;; i32 0..10
  (global $WOOD i32 (i32.const 16404))   ;; i32
  (global $ROCK i32 (i32.const 16408))   ;; i32
  (global $APPL i32 (i32.const 16412))   ;; i32
  (global $AXE  i32 (i32.const 16416))   ;; i32 0/1
  (global $PICK i32 (i32.const 16420))   ;; i32 0/1/2
  (global $SWRD i32 (i32.const 16424))   ;; i32 0/1/2
  (global $SEL  i32 (i32.const 16428))   ;; i32 0 hand 1 axe 2 pick 3 sword
  (global $TIME i32 (i32.const 16432))   ;; f32 0..120 wraps (day 0-60, night 60-120)
  (global $ELAP i32 (i32.const 16436))   ;; f32 survival seconds (never wraps)
  (global $SCD  i32 (i32.const 16440))   ;; f32 swing cooldown
  (global $HCD  i32 (i32.const 16444))   ;; f32 player hurt cooldown
  (global $BX   i32 (i32.const 16448))   ;; i32 break-target tile x (-1 none)
  (global $BY   i32 (i32.const 16452))   ;; i32 break-target tile y
  (global $BHP  i32 (i32.const 16456))   ;; i32 hit points left on break target
  (global $SPNT i32 (i32.const 16460))   ;; f32 zombie spawn timer
  (global $DDNT i32 (i32.const 16464))   ;; f32 daytime despawn timer
  (global $RES  i32 (i32.const 16468))   ;; i32 last swing result code
  ;; mobs at 16512: 6 * 16 bytes (f32 x, f32 y, i32 hp, f32 hurt-cd)
  (global $MOBS i32 (i32.const 16512))

  ;; input + runtime rng (globals: not part of the pokeable state contract)
  (global $inL (mut i32) (i32.const 0))
  (global $inR (mut i32) (i32.const 0))
  (global $inU (mut i32) (i32.const 0))
  (global $inD (mut i32) (i32.const 0))
  (global $rnd (mut i32) (i32.const 12345))

  ;; ---------- helpers ----------
  (func $taddr (param $tx i32) (param $ty i32) (result i32)
    (i32.add (i32.mul (local.get $ty) (i32.const 128)) (local.get $tx)))

  (func $oob (param $tx i32) (param $ty i32) (result i32)
    (i32.or (i32.lt_s (local.get $tx) (i32.const 0))
      (i32.or (i32.lt_s (local.get $ty) (i32.const 0))
        (i32.or (i32.ge_s (local.get $tx) (i32.const 128))
                (i32.ge_s (local.get $ty) (i32.const 128))))))

  ;; bounds-safe tile read; out of bounds reads as water
  (func $tile (param $tx i32) (param $ty i32) (result i32)
    (if (result i32) (call $oob (local.get $tx) (local.get $ty))
      (then (i32.const 0))
      (else (i32.load8_u (call $taddr (local.get $tx) (local.get $ty))))))

  (func $solid_tile (param $t i32) (result i32)
    (i32.or (i32.eq (local.get $t) (i32.const 0))
      (i32.or (i32.eq (local.get $t) (i32.const 4))
              (i32.eq (local.get $t) (i32.const 5)))))

  ;; out-of-world counts as solid so nobody swims off the map
  (func $solid_at (param $tx i32) (param $ty i32) (result i32)
    (if (result i32) (call $oob (local.get $tx) (local.get $ty))
      (then (i32.const 1))
      (else (call $solid_tile (i32.load8_u (call $taddr (local.get $tx) (local.get $ty)))))))

  (func $cb (param $x f32) (param $y f32) (result i32)
    (call $solid_at
      (i32.shr_s (i32.trunc_f32_s (local.get $x)) (i32.const 3))
      (i32.shr_s (i32.trunc_f32_s (local.get $y)) (i32.const 3))))

  ;; would a box centred at (cx,cy) with the given half-size hit solid ground?
  (func $blocked (param $cx f32) (param $cy f32) (param $half f32) (result i32)
    (i32.or (call $cb (f32.sub (local.get $cx) (local.get $half)) (f32.sub (local.get $cy) (local.get $half)))
      (i32.or (call $cb (f32.add (local.get $cx) (local.get $half)) (f32.sub (local.get $cy) (local.get $half)))
        (i32.or (call $cb (f32.sub (local.get $cx) (local.get $half)) (f32.add (local.get $cy) (local.get $half)))
                (call $cb (f32.add (local.get $cx) (local.get $half)) (f32.add (local.get $cy) (local.get $half)))))))

  ;; deterministic spatial hash -> 0..0x7fffffff
  (func $hash (param $x i32) (param $y i32) (result i32)
    (local $h i32)
    (local.set $h (i32.add (i32.mul (local.get $x) (i32.const 374761393)) (i32.mul (local.get $y) (i32.const 668265263))))
    (local.set $h (i32.add (local.get $h) (i32.const 1442695041)))
    (local.set $h (i32.xor (local.get $h) (i32.shr_u (local.get $h) (i32.const 13))))
    (local.set $h (i32.mul (local.get $h) (i32.const 1274126177)))
    (local.set $h (i32.xor (local.get $h) (i32.shr_u (local.get $h) (i32.const 16))))
    (i32.and (local.get $h) (i32.const 2147483647)))

  ;; runtime rng 0..99
  (func $r100 (result i32)
    (global.set $rnd (i32.add (i32.mul (global.get $rnd) (i32.const 1103515245)) (i32.const 12345)))
    (i32.rem_u (i32.shr_u (global.get $rnd) (i32.const 16)) (i32.const 100)))

  ;; facing unit vector: 0 down (0,1) 1 left (-1,0) 2 up (0,-1) 3 right (1,0)
  (func $fdx (param $d i32) (result i32)
    (if (result i32) (i32.eq (local.get $d) (i32.const 1))
      (then (i32.const -1))
      (else (if (result i32) (i32.eq (local.get $d) (i32.const 3))
        (then (i32.const 1)) (else (i32.const 0))))))
  (func $fdy (param $d i32) (result i32)
    (if (result i32) (i32.eq (local.get $d) (i32.const 0))
      (then (i32.const 1))
      (else (if (result i32) (i32.eq (local.get $d) (i32.const 2))
        (then (i32.const -1)) (else (i32.const 0))))))

  (func $min2 (param $a i32) (param $b i32) (result i32)
    (select (local.get $a) (local.get $b) (i32.lt_s (local.get $a) (local.get $b))))
  (func $max2 (param $a i32) (param $b i32) (result i32)
    (select (local.get $a) (local.get $b) (i32.gt_s (local.get $a) (local.get $b))))
  (func $abs2 (param $a i32) (result i32)
    (select (i32.sub (i32.const 0) (local.get $a)) (local.get $a) (i32.lt_s (local.get $a) (i32.const 0))))

  ;; ---------- world generation ----------
  (func $gen
    (local $x i32) (local $y i32) (local $m i32) (local $h i32) (local $t i32)
    (local $dx i32) (local $dy i32)
    (global.set $rnd (i32.const 12345))
    (local.set $y (i32.const 0))
    (loop $yl
      (local.set $x (i32.const 0))
      (loop $xl
        ;; distance to the nearest map edge
        (local.set $m (call $min2 (local.get $x) (local.get $y)))
        (local.set $m (call $min2 (local.get $m) (i32.sub (i32.const 127) (local.get $x))))
        (local.set $m (call $min2 (local.get $m) (i32.sub (i32.const 127) (local.get $y))))
        (if (i32.lt_s (local.get $m) (i32.const 2))
          (then (local.set $t (i32.const 0)))
          (else
            (if (i32.lt_s (local.get $m) (i32.const 4))
              (then (local.set $t (i32.const 1)))
              (else
                ;; 4x4-block value noise keeps everything chunky
                (local.set $h (i32.rem_u (call $hash (i32.shr_s (local.get $x) (i32.const 2)) (i32.shr_s (local.get $y) (i32.const 2))) (i32.const 100)))
                (if (i32.lt_s (local.get $h) (i32.const 8))
                  (then (local.set $t (i32.const 0)))
                  (else
                    (if (i32.lt_s (local.get $h) (i32.const 15))
                      (then (local.set $t (i32.const 1)))
                      (else
                        (if (i32.lt_s (local.get $h) (i32.const 74))
                          (then (local.set $t (i32.const 2)))
                          (else
                            (if (i32.lt_s (local.get $h) (i32.const 88))
                              (then (local.set $t (i32.const 3)))
                              (else (local.set $t (i32.const 5))))))))))))
                ;; trees only on grass, different hash salt
                (if (i32.eq (local.get $t) (i32.const 2))
                  (then
                    (if (i32.lt_s (i32.rem_u (call $hash (i32.add (local.get $x) (i32.const 99991)) (local.get $y)) (i32.const 100)) (i32.const 12))
                      (then (local.set $t (i32.const 4))))))))
        (i32.store8 (call $taddr (local.get $x) (local.get $y)) (local.get $t))
        (local.set $x (i32.add (local.get $x) (i32.const 1)))
        (br_if $xl (i32.lt_s (local.get $x) (i32.const 128))))
      (local.set $y (i32.add (local.get $y) (i32.const 1)))
      (br_if $yl (i32.lt_s (local.get $y) (i32.const 128))))
    ;; clear a safe spawn clearing around the middle of the island
    (local.set $dy (i32.const -3))
    (loop $cl
      (local.set $dx (i32.const -3))
      (loop $clx
        (i32.store8 (call $taddr (i32.add (i32.const 64) (local.get $dx)) (i32.add (i32.const 64) (local.get $dy))) (i32.const 2))
        (local.set $dx (i32.add (local.get $dx) (i32.const 1)))
        (br_if $clx (i32.lt_s (local.get $dx) (i32.const 4))))
      (local.set $dy (i32.add (local.get $dy) (i32.const 1)))
      (br_if $cl (i32.lt_s (local.get $dy) (i32.const 4)))))

  ;; ---------- inventory / tool helpers ----------
  (func $sel_axe (result i32)
    (i32.and (i32.eq (i32.load (global.get $SEL)) (i32.const 1)) (i32.gt_s (i32.load (global.get $AXE)) (i32.const 0))))
  (func $sel_pick (result i32)
    (i32.and (i32.eq (i32.load (global.get $SEL)) (i32.const 2)) (i32.gt_s (i32.load (global.get $PICK)) (i32.const 0))))
  (func $sel_sword (result i32)
    (i32.and (i32.eq (i32.load (global.get $SEL)) (i32.const 3)) (i32.gt_s (i32.load (global.get $SWRD)) (i32.const 0))))

  (func $add (param $addr i32) (param $n i32)
    (i32.store (local.get $addr) (i32.add (i32.load (local.get $addr)) (local.get $n))))

  ;; ---------- reset ----------
  (func (export "reset")
    (local $i i32)
    (call $gen)
    (f32.store (global.get $PX) (f32.const 516))
    (f32.store (global.get $PY) (f32.const 516))
    (i32.store (global.get $DIR) (i32.const 0))
    (i32.store (global.get $HP) (i32.const 10))
    (i32.store (global.get $WOOD) (i32.const 0))
    (i32.store (global.get $ROCK) (i32.const 0))
    (i32.store (global.get $APPL) (i32.const 0))
    (i32.store (global.get $AXE) (i32.const 0))
    (i32.store (global.get $PICK) (i32.const 0))
    (i32.store (global.get $SWRD) (i32.const 0))
    (i32.store (global.get $SEL) (i32.const 0))
    (f32.store (global.get $TIME) (f32.const 0))
    (f32.store (global.get $ELAP) (f32.const 0))
    (f32.store (global.get $SCD) (f32.const 0))
    (f32.store (global.get $HCD) (f32.const 0))
    (i32.store (global.get $BX) (i32.const -1))
    (i32.store (global.get $BY) (i32.const -1))
    (i32.store (global.get $BHP) (i32.const 0))
    (f32.store (global.get $SPNT) (f32.const 0))
    (f32.store (global.get $DDNT) (f32.const 4))
    (i32.store (global.get $RES) (i32.const 0))
    (global.set $inL (i32.const 0))
    (global.set $inR (i32.const 0))
    (global.set $inU (i32.const 0))
    (global.set $inD (i32.const 0))
    (local.set $i (i32.const 0))
    (loop $ml
      (i32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8))) (i32.const 0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $ml (i32.lt_s (local.get $i) (i32.const 6)))))

  ;; ---------- input ----------
  (func (export "set_input") (param $l i32) (param $r i32) (param $u i32) (param $d i32)
    (global.set $inL (local.get $l))
    (global.set $inR (local.get $r))
    (global.set $inU (local.get $u))
    (global.set $inD (local.get $d)))

  (func (export "select") (param $s i32)
    (if (i32.and (i32.ge_s (local.get $s) (i32.const 0)) (i32.le_s (local.get $s) (i32.const 3)))
      (then (i32.store (global.get $SEL) (local.get $s)))))

  ;; ---------- swing: mine tiles / hit zombies ----------
  ;; result codes: 0 nothing, 1 hit, 2 broke block, 3 need pickaxe, 4 wrong tool
  (func (export "swing") (result i32)
    (local $d i32) (local $ax i32) (local $ay i32)
    (local $fx f32) (local $fy f32)
    (local $tx i32) (local $ty i32) (local $t i32)
    (local $i i32) (local $dmg i32)
    (local $mx f32) (local $my f32)
    (if (result i32) (f32.gt (f32.load (global.get $SCD)) (f32.const 0))
      (then (i32.const 0))
      (else
        (f32.store (global.get $SCD) (f32.const 0.22))
        (local.set $d (i32.load (global.get $DIR)))
        (local.set $ax (call $fdx (local.get $d)))
        (local.set $ay (call $fdy (local.get $d)))
        (local.set $fx (f32.add (f32.load (global.get $PX)) (f32.mul (f32.convert_i32_s (local.get $ax)) (f32.const 7))))
        (local.set $fy (f32.add (f32.load (global.get $PY)) (f32.mul (f32.convert_i32_s (local.get $ay)) (f32.const 7))))
        ;; zombies first: anything within 5px of the swing point takes a hit
        (local.set $i (i32.const 0))
        (loop $ml
          (local.set $mx (f32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 0)))))
          (local.set $my (f32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 4)))))
          (if (i32.gt_s (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))) (i32.const 0))
            (then
              (if (i32.and (f32.le (f32.abs (f32.sub (local.get $mx) (local.get $fx))) (f32.const 5))
                           (f32.le (f32.abs (f32.sub (local.get $my) (local.get $fy))) (f32.const 5)))
                (then
                  (local.set $dmg (i32.const 1))
                  (if (call $sel_axe) (then (local.set $dmg (i32.const 2))))
                  (if (call $sel_sword)
                    (then (local.set $dmg (if (result i32) (i32.eq (i32.load (global.get $SWRD)) (i32.const 2)) (then (i32.const 5)) (else (i32.const 3))))))
                  (i32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))
                    (i32.sub (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))) (local.get $dmg)))
                  (i32.store (global.get $RES) (i32.const 1))
                  (return (i32.const 1))))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br_if $ml (i32.lt_s (local.get $i) (i32.const 6))))
        ;; tile in front of the player
        (local.set $tx (i32.add (i32.shr_s (i32.trunc_f32_s (f32.load (global.get $PX))) (i32.const 3)) (local.get $ax)))
        (local.set $ty (i32.add (i32.shr_s (i32.trunc_f32_s (f32.load (global.get $PY))) (i32.const 3)) (local.get $ay)))
        (local.set $t (call $tile (local.get $tx) (local.get $ty)))
        (if (i32.eq (local.get $t) (i32.const 4)) ;; tree
          (then
            (if (call $sel_sword)
              (then (i32.store (global.get $RES) (i32.const 4)) (return (i32.const 4))))
            ;; fresh target? restart its hit points
            (if (i32.or (i32.ne (i32.load (global.get $BX)) (local.get $tx)) (i32.ne (i32.load (global.get $BY)) (local.get $ty)))
              (then
                (i32.store (global.get $BX) (local.get $tx))
                (i32.store (global.get $BY) (local.get $ty))
                (i32.store (global.get $BHP) (i32.const 5))))
            (local.set $dmg (i32.const 1))
            (if (call $sel_axe) (then (local.set $dmg (i32.const 2))))
            (i32.store (global.get $BHP) (i32.sub (i32.load (global.get $BHP)) (local.get $dmg)))
            (call $add (global.get $WOOD) (i32.const 1))       ;; wood drops per hit
            (if (i32.lt_s (call $r100) (i32.const 25))         ;; apples too: hand = more hits = more apples
              (then (call $add (global.get $APPL) (i32.const 1))))
            (if (i32.le_s (i32.load (global.get $BHP)) (i32.const 0))
              (then
                (i32.store8 (call $taddr (local.get $tx) (local.get $ty)) (i32.const 2))
                (i32.store (global.get $BX) (i32.const -1))
                (i32.store (global.get $RES) (i32.const 2))
                (return (i32.const 2))))
            (i32.store (global.get $RES) (i32.const 1))
            (return (i32.const 1))))
        (if (i32.eq (local.get $t) (i32.const 5)) ;; stone
          (then
            (if (i32.eqz (call $sel_pick))
              (then
                (if (i32.gt_s (i32.load (global.get $PICK)) (i32.const 0))
                  (then (i32.store (global.get $RES) (i32.const 4)) (return (i32.const 4)))  ;; wrong slot selected
                  (else (i32.store (global.get $RES) (i32.const 3)) (return (i32.const 3)))))) ;; no pickaxe at all
            (if (i32.or (i32.ne (i32.load (global.get $BX)) (local.get $tx)) (i32.ne (i32.load (global.get $BY)) (local.get $ty)))
              (then
                (i32.store (global.get $BX) (local.get $tx))
                (i32.store (global.get $BY) (local.get $ty))
                (i32.store (global.get $BHP) (i32.const 3))))
            (local.set $dmg (if (result i32) (i32.eq (i32.load (global.get $PICK)) (i32.const 2)) (then (i32.const 2)) (else (i32.const 1))))
            (i32.store (global.get $BHP) (i32.sub (i32.load (global.get $BHP)) (local.get $dmg)))
            (call $add (global.get $ROCK) (i32.const 1))
            (if (i32.le_s (i32.load (global.get $BHP)) (i32.const 0))
              (then
                (i32.store8 (call $taddr (local.get $tx) (local.get $ty)) (i32.const 3))
                (i32.store (global.get $BX) (i32.const -1))
                (i32.store (global.get $RES) (i32.const 2))
                (return (i32.const 2))))
            (i32.store (global.get $RES) (i32.const 1))
            (return (i32.const 1))))
        (if (i32.eq (local.get $t) (i32.const 2)) ;; grass -> dirt path
          (then
            (if (call $sel_sword)
              (then (i32.store (global.get $RES) (i32.const 4)) (return (i32.const 4))))
            (i32.store8 (call $taddr (local.get $tx) (local.get $ty)) (i32.const 3))
            (i32.store (global.get $BX) (i32.const -1))
            (i32.store (global.get $RES) (i32.const 1))
            (return (i32.const 1))))
        (i32.store (global.get $RES) (i32.const 0))
        (i32.const 0))))

  ;; ---------- crafting (Minicraft-flavoured, 5 wood per tool) ----------
  ;; id 0 axe 5w | 1 pick 5w | 2 sword 5w | 3 stone pick 5w5r | 4 stone sword 5w5r
  ;; returns 1 crafted, 2 already owned, 0 cannot afford
  (func (export "craft") (param $id i32) (result i32)
    (if (result i32) (i32.eq (local.get $id) (i32.const 0))
      (then
        (if (result i32) (i32.gt_s (i32.load (global.get $AXE)) (i32.const 0))
          (then (i32.const 2))
          (else
            (if (result i32) (i32.ge_s (i32.load (global.get $WOOD)) (i32.const 5))
              (then
                (call $add (global.get $WOOD) (i32.const -5))
                (i32.store (global.get $AXE) (i32.const 1))
                (i32.const 1))
              (else (i32.const 0))))))
      (else
        (if (result i32) (i32.eq (local.get $id) (i32.const 1))
          (then
            (if (result i32) (i32.gt_s (i32.load (global.get $PICK)) (i32.const 0))
              (then (i32.const 2))
              (else
                (if (result i32) (i32.ge_s (i32.load (global.get $WOOD)) (i32.const 5))
                  (then
                    (call $add (global.get $WOOD) (i32.const -5))
                    (i32.store (global.get $PICK) (i32.const 1))
                    (i32.const 1))
                  (else (i32.const 0))))))
          (else
            (if (result i32) (i32.eq (local.get $id) (i32.const 2))
              (then
                (if (result i32) (i32.gt_s (i32.load (global.get $SWRD)) (i32.const 0))
                  (then (i32.const 2))
                  (else
                    (if (result i32) (i32.ge_s (i32.load (global.get $WOOD)) (i32.const 5))
                      (then
                        (call $add (global.get $WOOD) (i32.const -5))
                        (i32.store (global.get $SWRD) (i32.const 1))
                        (i32.const 1))
                      (else (i32.const 0))))))
              (else
                (if (result i32) (i32.eq (local.get $id) (i32.const 3))
                  (then
                    (if (result i32) (i32.ge_s (i32.load (global.get $PICK)) (i32.const 2))
                      (then (i32.const 2))
                      (else
                        (if (result i32) (i32.and (i32.ge_s (i32.load (global.get $WOOD)) (i32.const 5)) (i32.ge_s (i32.load (global.get $ROCK)) (i32.const 5)))
                          (then
                            (call $add (global.get $WOOD) (i32.const -5))
                            (call $add (global.get $ROCK) (i32.const -5))
                            (i32.store (global.get $PICK) (i32.const 2))
                            (i32.const 1))
                          (else (i32.const 0))))))
                  (else
                    (if (result i32) (i32.eq (local.get $id) (i32.const 4))
                      (then
                        (if (result i32) (i32.ge_s (i32.load (global.get $SWRD)) (i32.const 2))
                          (then (i32.const 2))
                          (else
                            (if (result i32) (i32.and (i32.ge_s (i32.load (global.get $WOOD)) (i32.const 5)) (i32.ge_s (i32.load (global.get $ROCK)) (i32.const 5)))
                              (then
                                (call $add (global.get $WOOD) (i32.const -5))
                                (call $add (global.get $ROCK) (i32.const -5))
                                (i32.store (global.get $SWRD) (i32.const 2))
                                (i32.const 1))
                              (else (i32.const 0))))))
                      (else (i32.const 0))))))))))))

  ;; ---------- eat an apple: 1 ate, 2 already full, 0 none ----------
  (func (export "use") (result i32)
    (if (result i32) (i32.le_s (i32.load (global.get $HP)) (i32.const 8))
      (then
        (if (result i32) (i32.gt_s (i32.load (global.get $APPL)) (i32.const 0))
          (then
            (call $add (global.get $APPL) (i32.const -1))
            (call $add (global.get $HP) (i32.const 2))
            (i32.const 1))
          (else (i32.const 0))))
      (else (i32.const 2))))

  ;; ---------- zombie spawn / despawn ----------
  (func $spawn_zombie
    (local $i i32) (local $k i32)
    (local $tx i32) (local $ty i32) (local $rx i32) (local $ry i32)
    ;; free slot?
    (local.set $i (i32.const -1))
    (local.set $k (i32.const 0))
    (loop $sl
      (if (i32.eqz (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $k) (i32.const 16)) (i32.const 8)))))
        (then (if (i32.eq (local.get $i) (i32.const -1)) (then (local.set $i (local.get $k))))))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $sl (i32.lt_s (local.get $k) (i32.const 6))))
    (if (i32.eq (local.get $i) (i32.const -1)) (then (return)))
    ;; ring spot: chebyshev distance 6..12 tiles from the player, on dry land
    (local.set $k (i32.const 0))
    (loop $rl
      (local.set $rx (i32.sub (i32.rem_u (call $r100) (i32.const 25)) (i32.const 12)))
      (local.set $ry (i32.sub (i32.rem_u (call $r100) (i32.const 25)) (i32.const 12)))
      (local.set $tx (i32.add (i32.shr_s (i32.trunc_f32_s (f32.load (global.get $PX))) (i32.const 3)) (local.get $rx)))
      (local.set $ty (i32.add (i32.shr_s (i32.trunc_f32_s (f32.load (global.get $PY))) (i32.const 3)) (local.get $ry)))
      (if (i32.and (i32.ge_s (call $max2 (call $abs2 (local.get $rx)) (call $abs2 (local.get $ry))) (i32.const 6))
                   (i32.eqz (call $solid_at (local.get $tx) (local.get $ty))))
        (then
          (f32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 0)))
            (f32.add (f32.convert_i32_s (i32.mul (local.get $tx) (i32.const 8))) (f32.const 4)))
          (f32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 4)))
            (f32.add (f32.convert_i32_s (i32.mul (local.get $ty) (i32.const 8))) (f32.const 4)))
          (i32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8))) (i32.const 4))
          (f32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 12))) (f32.const 0))
          (return)))
      (local.set $k (i32.add (local.get $k) (i32.const 1)))
      (br_if $rl (i32.lt_s (local.get $k) (i32.const 14)))))

  (func $mob_alive_count (result i32)
    (local $i i32) (local $n i32)
    (loop $l
      (if (i32.gt_s (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))) (i32.const 0))
        (then (local.set $n (i32.add (local.get $n) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (i32.const 6))))
    (local.get $n))

  ;; ---------- per-frame update ----------
  (func (export "update") (param $dt f32)
    (local $i i32)
    (local $dx i32) (local $dy i32)
    (local $nx f32) (local $ny f32) (local $step f32)
    (local $mx f32) (local $my f32) (local $mdx f32) (local $mdy f32)
    (local $mhp i32) (local $spd f32)
    (if (i32.le_s (i32.load (global.get $HP)) (i32.const 0)) (then (return)))
    ;; clock: 120s cycle, elapsed never wraps
    (f32.store (global.get $TIME) (f32.add (f32.load (global.get $TIME)) (local.get $dt)))
    (if (f32.ge (f32.load (global.get $TIME)) (f32.const 120))
      (then (f32.store (global.get $TIME) (f32.sub (f32.load (global.get $TIME)) (f32.const 120)))))
    (f32.store (global.get $ELAP) (f32.add (f32.load (global.get $ELAP)) (local.get $dt)))
    (if (f32.gt (f32.load (global.get $SCD)) (f32.const 0))
      (then (f32.store (global.get $SCD) (f32.max (f32.const 0) (f32.sub (f32.load (global.get $SCD)) (local.get $dt))))))
    (if (f32.gt (f32.load (global.get $HCD)) (f32.const 0))
      (then (f32.store (global.get $HCD) (f32.max (f32.const 0) (f32.sub (f32.load (global.get $HCD)) (local.get $dt))))))
    ;; player movement (40 px/s, axis-separated collision, 3px half-box)
    (local.set $dx (i32.sub (global.get $inR) (global.get $inL)))
    (local.set $dy (i32.sub (global.get $inD) (global.get $inU)))
    (local.set $step (f32.mul (f32.const 40) (local.get $dt)))
    (if (i32.ne (local.get $dx) (i32.const 0))
      (then
        (local.set $nx (f32.add (f32.load (global.get $PX)) (f32.mul (f32.convert_i32_s (local.get $dx)) (local.get $step))))
        (if (i32.eqz (call $blocked (local.get $nx) (f32.load (global.get $PY)) (f32.const 3)))
          (then (f32.store (global.get $PX) (local.get $nx))))
        (i32.store (global.get $DIR) (if (result i32) (i32.lt_s (local.get $dx) (i32.const 0)) (then (i32.const 1)) (else (i32.const 3))))))
    (if (i32.ne (local.get $dy) (i32.const 0))
      (then
        (local.set $ny (f32.add (f32.load (global.get $PY)) (f32.mul (f32.convert_i32_s (local.get $dy)) (local.get $step))))
        (if (i32.eqz (call $blocked (f32.load (global.get $PX)) (local.get $ny) (f32.const 3)))
          (then (f32.store (global.get $PY) (local.get $ny))))
        (if (i32.eqz (local.get $dx))
          (then (i32.store (global.get $DIR) (if (result i32) (i32.lt_s (local.get $dy) (i32.const 0)) (then (i32.const 2)) (else (i32.const 0))))))))
    ;; zombies
    (local.set $i (i32.const 0))
    (loop $ml
      (local.set $mhp (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))))
      (if (i32.gt_s (local.get $mhp) (i32.const 0))
        (then
          (local.set $mx (f32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 0)))))
          (local.set $my (f32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 4)))))
          (local.set $mdx (f32.sub (f32.load (global.get $PX)) (local.get $mx)))
          (local.set $mdy (f32.sub (f32.load (global.get $PY)) (local.get $my)))
          ;; contact damage
          (if (i32.and (f32.le (f32.abs (local.get $mdx)) (f32.const 6)) (f32.le (f32.abs (local.get $mdy)) (f32.const 6)))
            (then
              (if (f32.eq (f32.load (global.get $HCD)) (f32.const 0))
                (then
                  (call $add (global.get $HP) (i32.const -1))
                  (f32.store (global.get $HCD) (f32.const 1))))))
          ;; chase: walk the dominant axis, fall back to the other one
          (local.set $spd (f32.mul (f32.const 20) (local.get $dt)))
          (if (f32.ge (f32.abs (local.get $mdx)) (f32.abs (local.get $mdy)))
            (then
              (local.set $nx (f32.add (local.get $mx) (f32.mul (if (result f32) (f32.gt (local.get $mdx) (f32.const 0)) (then (f32.const 1)) (else (f32.const -1))) (local.get $spd))))
              (if (i32.eqz (call $blocked (local.get $nx) (local.get $my) (f32.const 2)))
                (then (local.set $mx (local.get $nx)))
                (else
                  (local.set $ny (f32.add (local.get $my) (f32.mul (if (result f32) (f32.gt (local.get $mdy) (f32.const 0)) (then (f32.const 1)) (else (f32.const -1))) (local.get $spd))))
                  (if (i32.eqz (call $blocked (local.get $mx) (local.get $ny) (f32.const 2)))
                    (then (local.set $my (local.get $ny)))))))
            (else
              (local.set $ny (f32.add (local.get $my) (f32.mul (if (result f32) (f32.gt (local.get $mdy) (f32.const 0)) (then (f32.const 1)) (else (f32.const -1))) (local.get $spd))))
              (if (i32.eqz (call $blocked (local.get $mx) (local.get $ny) (f32.const 2)))
                (then (local.set $my (local.get $ny)))
                (else
                  (local.set $nx (f32.add (local.get $mx) (f32.mul (if (result f32) (f32.gt (local.get $mdx) (f32.const 0)) (then (f32.const 1)) (else (f32.const -1))) (local.get $spd))))
                  (if (i32.eqz (call $blocked (local.get $nx) (local.get $my) (f32.const 2)))
                    (then (local.set $mx (local.get $nx))))))))
          (f32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 0))) (local.get $mx))
          (f32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 4))) (local.get $my))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $ml (i32.lt_s (local.get $i) (i32.const 6))))
    ;; night spawns zombies, day burns them off
    (if (f32.ge (f32.load (global.get $TIME)) (f32.const 60))
      (then ;; night
        (f32.store (global.get $SPNT) (f32.sub (f32.load (global.get $SPNT)) (local.get $dt)))
        (if (i32.and (f32.le (f32.load (global.get $SPNT)) (f32.const 0)) (i32.lt_s (call $mob_alive_count) (i32.const 5)))
          (then
            (f32.store (global.get $SPNT) (f32.const 2.5))
            (call $spawn_zombie))))
      (else ;; day
        (f32.store (global.get $DDNT) (f32.sub (f32.load (global.get $DDNT)) (local.get $dt)))
        (if (i32.and (f32.le (f32.load (global.get $DDNT)) (f32.const 0)) (i32.gt_s (call $mob_alive_count) (i32.const 0)))
          (then
            (f32.store (global.get $DDNT) (f32.const 4))
            (local.set $i (i32.const 0))
            (loop $dl
              (if (i32.gt_s (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))) (i32.const 0))
                (then
                  (i32.store (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8))) (i32.const 0))
                  (return)))
              (local.set $i (i32.add (local.get $i) (i32.const 1)))
              (br_if $dl (i32.lt_s (local.get $i) (i32.const 6)))))))))

  ;; ---------- exports: reads ----------
  (func (export "get_px") (result f32) (f32.load (global.get $PX)))
  (func (export "get_py") (result f32) (f32.load (global.get $PY)))
  (func (export "get_dir") (result i32) (i32.load (global.get $DIR)))
  (func (export "get_hp") (result i32) (i32.load (global.get $HP)))
  (func (export "get_time") (result f32) (f32.load (global.get $TIME)))
  (func (export "get_score") (result f32) (f32.load (global.get $ELAP)))
  (func (export "is_alive") (result i32) (i32.gt_s (i32.load (global.get $HP)) (i32.const 0)))
  (func (export "is_night") (result i32) (f32.ge (f32.load (global.get $TIME)) (f32.const 60)))
  (func (export "get_tile") (param $tx i32) (param $ty i32) (result i32)
    (call $tile (local.get $tx) (local.get $ty)))
  (func (export "get_sel") (result i32) (i32.load (global.get $SEL)))
  (func (export "get_result") (result i32) (i32.load (global.get $RES)))
  (func (export "get_break_hp") (result i32)
    (if (result i32) (i32.lt_s (i32.load (global.get $BX)) (i32.const 0))
      (then (i32.const 0)) (else (i32.load (global.get $BHP)))))
  (func (export "get_bx") (result i32) (i32.load (global.get $BX)))
  (func (export "get_by") (result i32) (i32.load (global.get $BY)))
  (func (export "get_inv") (param $id i32) (result i32)
    (if (result i32) (i32.eq (local.get $id) (i32.const 0))
      (then (i32.load (global.get $WOOD)))
      (else (if (result i32) (i32.eq (local.get $id) (i32.const 1))
        (then (i32.load (global.get $ROCK))) (else (i32.load (global.get $APPL)))))))
  (func (export "get_tool") (param $id i32) (result i32)
    (if (result i32) (i32.eq (local.get $id) (i32.const 0))
      (then (i32.load (global.get $AXE)))
      (else (if (result i32) (i32.eq (local.get $id) (i32.const 1))
        (then (i32.load (global.get $PICK))) (else (i32.load (global.get $SWRD)))))))
  (func (export "get_mob_count") (result i32) (call $mob_alive_count))
  (func (export "get_mob_x") (param $i i32) (result f32)
    (f32.load (i32.add (global.get $MOBS) (i32.mul (local.get $i) (i32.const 16)))))
  (func (export "get_mob_y") (param $i i32) (result f32)
    (f32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 4)))))
  (func (export "get_mob_hp") (param $i i32) (result i32)
    (i32.load (i32.add (global.get $MOBS) (i32.add (i32.mul (local.get $i) (i32.const 16)) (i32.const 8)))))

  ;; embedded art directory: i32 (ptr,len) pairs at 20480
  (func (export "get_asset_ptr") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 20480) (i32.mul (local.get $i) (i32.const 8)))))
  (func (export "get_asset_len") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 20484) (i32.mul (local.get $i) (i32.const 8)))))

  ;; [[asset-data]] generated by tools/embed_assets.py — do not edit
(data (i32.const 20480) "pP\00\00\c4\01\00\004R\00\00\c4\01\00\00\f8S\00\00\c4\01\00\00\bcU\00\00\8a\01\00\00FW\00\00\fe\01\00\00DY\00\00\8a\01\00\00\ceZ\00\00\a0\03\00\00n^\00\00\b8\02\00\00&a\00\00~\02\00\00\a4c\00\00\b8\02\00\00\\f\00\00~\02\00\00\dah\00\00D\02\00\00\1ek\00\00~\02\00\00\9cm\00\00\b9(\00\00<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#4fae4f\"/>\0a  <rect x=\"1\" y=\"1\" width=\"2\" height=\"1\" fill=\"#6ecb5f\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"2\" fill=\"#3f8f3f\"/>\0a  <rect x=\"2\" y=\"4\" width=\"1\" height=\"2\" fill=\"#3f8f3f\"/>\0a  <rect x=\"6\" y=\"6\" width=\"2\" height=\"1\" fill=\"#6ecb5f\"/>\0a  <rect x=\"0\" y=\"6\" width=\"1\" height=\"1\" fill=\"#3f8f3f\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#8a5a34\"/>\0a  <rect x=\"1\" y=\"1\" width=\"2\" height=\"1\" fill=\"#6e4426\"/>\0a  <rect x=\"5\" y=\"2\" width=\"2\" height=\"1\" fill=\"#a06a3c\"/>\0a  <rect x=\"3\" y=\"4\" width=\"1\" height=\"2\" fill=\"#6e4426\"/>\0a  <rect x=\"6\" y=\"5\" width=\"1\" height=\"2\" fill=\"#6e4426\"/>\0a  <rect x=\"0\" y=\"6\" width=\"2\" height=\"1\" fill=\"#a06a3c\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#dcc98a\"/>\0a  <rect x=\"2\" y=\"1\" width=\"1\" height=\"1\" fill=\"#c9b26e\"/>\0a  <rect x=\"6\" y=\"2\" width=\"1\" height=\"1\" fill=\"#efe0ab\"/>\0a  <rect x=\"4\" y=\"4\" width=\"2\" height=\"1\" fill=\"#c9b26e\"/>\0a  <rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#efe0ab\"/>\0a  <rect x=\"6\" y=\"6\" width=\"1\" height=\"1\" fill=\"#c9b26e\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#3f76d4\"/>\0a  <rect x=\"0\" y=\"1\" width=\"3\" height=\"1\" fill=\"#5f96ef\"/>\0a  <rect x=\"4\" y=\"3\" width=\"3\" height=\"1\" fill=\"#5f96ef\"/>\0a  <rect x=\"1\" y=\"5\" width=\"3\" height=\"1\" fill=\"#2f5cb0\"/>\0a  <rect x=\"5\" y=\"7\" width=\"3\" height=\"1\" fill=\"#2f5cb0\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#4fae4f\"/>\0a  <rect x=\"1\" y=\"0\" width=\"6\" height=\"5\" fill=\"#2f8f3f\"/>\0a  <rect x=\"2\" y=\"1\" width=\"3\" height=\"2\" fill=\"#46b450\"/>\0a  <rect x=\"0\" y=\"2\" width=\"8\" height=\"2\" fill=\"#2f8f3f\"/>\0a  <rect x=\"3\" y=\"4\" width=\"2\" height=\"1\" fill=\"#46b450\"/>\0a  <rect x=\"3\" y=\"5\" width=\"2\" height=\"3\" fill=\"#5d4037\"/>\0a  <rect x=\"4\" y=\"6\" width=\"1\" height=\"2\" fill=\"#4a3327\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect width=\"8\" height=\"8\" fill=\"#8a5a34\"/>\0a  <rect x=\"1\" y=\"1\" width=\"6\" height=\"6\" fill=\"#9aa0a8\"/>\0a  <rect x=\"2\" y=\"2\" width=\"3\" height=\"2\" fill=\"#c2c8ce\"/>\0a  <rect x=\"5\" y=\"4\" width=\"2\" height=\"2\" fill=\"#6d7378\"/>\0a  <rect x=\"2\" y=\"5\" width=\"2\" height=\"1\" fill=\"#6d7378\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"1\" y=\"0\" width=\"6\" height=\"2\" fill=\"#2b2118\"/>\0a  <rect x=\"1\" y=\"2\" width=\"6\" height=\"2\" fill=\"#d8a37f\"/>\0a  <rect x=\"2\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffffff\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffffff\"/>\0a  <rect x=\"2\" y=\"3\" width=\"1\" height=\"1\" fill=\"#26506e\"/>\0a  <rect x=\"5\" y=\"3\" width=\"1\" height=\"1\" fill=\"#26506e\"/>\0a  <rect x=\"1\" y=\"4\" width=\"6\" height=\"2\" fill=\"#26a69a\"/>\0a  <rect x=\"0\" y=\"4\" width=\"1\" height=\"2\" fill=\"#d8a37f\"/>\0a  <rect x=\"7\" y=\"4\" width=\"1\" height=\"2\" fill=\"#d8a37f\"/>\0a  <rect x=\"3\" y=\"4\" width=\"2\" height=\"2\" fill=\"#1f857b\"/>\0a  <rect x=\"1\" y=\"6\" width=\"2\" height=\"2\" fill=\"#3d5a80\"/>\0a  <rect x=\"5\" y=\"6\" width=\"2\" height=\"2\" fill=\"#3d5a80\"/>\0a  <rect x=\"1\" y=\"7\" width=\"2\" height=\"1\" fill=\"#293241\"/>\0a  <rect x=\"5\" y=\"7\" width=\"2\" height=\"1\" fill=\"#293241\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"1\" y=\"0\" width=\"6\" height=\"3\" fill=\"#6ab04c\"/>\0a  <rect x=\"1\" y=\"3\" width=\"6\" height=\"1\" fill=\"#57953d\"/>\0a  <rect x=\"2\" y=\"1\" width=\"1\" height=\"1\" fill=\"#1a1a1a\"/>\0a  <rect x=\"5\" y=\"1\" width=\"1\" height=\"1\" fill=\"#1a1a1a\"/>\0a  <rect x=\"3\" y=\"2\" width=\"2\" height=\"1\" fill=\"#3d7a2b\"/>\0a  <rect x=\"1\" y=\"4\" width=\"6\" height=\"2\" fill=\"#2a9d8f\"/>\0a  <rect x=\"0\" y=\"4\" width=\"1\" height=\"3\" fill=\"#6ab04c\"/>\0a  <rect x=\"7\" y=\"4\" width=\"1\" height=\"3\" fill=\"#6ab04c\"/>\0a  <rect x=\"2\" y=\"6\" width=\"2\" height=\"2\" fill=\"#3d5a80\"/>\0a  <rect x=\"5\" y=\"6\" width=\"2\" height=\"2\" fill=\"#3d5a80\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"2\" y=\"5\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"3\" y=\"4\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"4\" y=\"3\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"4\" y=\"0\" width=\"3\" height=\"1\" fill=\"#b0b6bb\"/>\0a  <rect x=\"5\" y=\"1\" width=\"3\" height=\"2\" fill=\"#b0b6bb\"/>\0a  <rect x=\"6\" y=\"1\" width=\"1\" height=\"1\" fill=\"#dfe4e8\"/>\0a  <rect x=\"5\" y=\"3\" width=\"2\" height=\"1\" fill=\"#7d8388\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"2\" y=\"5\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"3\" y=\"4\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"4\" y=\"3\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"3\" y=\"0\" width=\"3\" height=\"1\" fill=\"#b0b6bb\"/>\0a  <rect x=\"2\" y=\"1\" width=\"2\" height=\"1\" fill=\"#b0b6bb\"/>\0a  <rect x=\"6\" y=\"1\" width=\"2\" height=\"1\" fill=\"#b0b6bb\"/>\0a  <rect x=\"1\" y=\"2\" width=\"2\" height=\"1\" fill=\"#7d8388\"/>\0a  <rect x=\"6\" y=\"2\" width=\"2\" height=\"1\" fill=\"#7d8388\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"6\" y=\"0\" width=\"2\" height=\"1\" fill=\"#dfe4e8\"/>\0a  <rect x=\"5\" y=\"1\" width=\"2\" height=\"1\" fill=\"#dfe4e8\"/>\0a  <rect x=\"4\" y=\"2\" width=\"2\" height=\"1\" fill=\"#c3c9cf\"/>\0a  <rect x=\"3\" y=\"3\" width=\"2\" height=\"1\" fill=\"#c3c9cf\"/>\0a  <rect x=\"2\" y=\"4\" width=\"2\" height=\"1\" fill=\"#a7adb3\"/>\0a  <rect x=\"1\" y=\"5\" width=\"2\" height=\"1\" fill=\"#8d9399\"/>\0a  <rect x=\"0\" y=\"5\" width=\"2\" height=\"1\" fill=\"#6d4c41\"/>\0a  <rect x=\"0\" y=\"6\" width=\"1\" height=\"1\" fill=\"#8a5a34\"/>\0a  <rect x=\"2\" y=\"4\" width=\"1\" height=\"1\" fill=\"#eef5ff\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\" viewBox=\"0 0 8 8\" shape-rendering=\"crispEdges\">\0a  <rect x=\"3\" y=\"0\" width=\"1\" height=\"2\" fill=\"#5d4037\"/>\0a  <rect x=\"4\" y=\"1\" width=\"2\" height=\"1\" fill=\"#43a047\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#43a047\"/>\0a  <rect x=\"2\" y=\"2\" width=\"4\" height=\"1\" fill=\"#e53935\"/>\0a  <rect x=\"1\" y=\"3\" width=\"6\" height=\"3\" fill=\"#e53935\"/>\0a  <rect x=\"2\" y=\"6\" width=\"4\" height=\"1\" fill=\"#e53935\"/>\0a  <rect x=\"3\" y=\"7\" width=\"2\" height=\"1\" fill=\"#c62828\"/>\0a  <rect x=\"2\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ff8a80\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"6\" height=\"6\" viewBox=\"0 0 6 6\" shape-rendering=\"crispEdges\">\0a  <rect x=\"0\" y=\"1\" width=\"2\" height=\"1\" fill=\"#ef4444\"/>\0a  <rect x=\"4\" y=\"1\" width=\"2\" height=\"1\" fill=\"#ef4444\"/>\0a  <rect x=\"0\" y=\"2\" width=\"6\" height=\"1\" fill=\"#ef4444\"/>\0a  <rect x=\"1\" y=\"3\" width=\"4\" height=\"1\" fill=\"#ef4444\"/>\0a  <rect x=\"2\" y=\"4\" width=\"2\" height=\"1\" fill=\"#ef4444\"/>\0a  <rect x=\"1\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ff8a80\"/>\0a  <rect x=\"1\" y=\"1\" width=\"1\" height=\"1\" fill=\"#b71c1c\"/>\0a  <rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#b71c1c\"/>\0a  <rect x=\"3\" y=\"4\" width=\"1\" height=\"1\" fill=\"#b71c1c\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"432\" height=\"64\" viewBox=\"0 0 54 8\" shape-rendering=\"crispEdges\">\0a  <!-- generated by tools/pixel_text.py -->\0a  <rect x=\"0\" y=\"0\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"0\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"1\" width=\"2\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"2\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"3\" y=\"1\" width=\"2\" height=\"1\" fill=\"#4fc357\"/><rect x=\"4\" y=\"2\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"2\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"3\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"2\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"3\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"1\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"5\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"0\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"7\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"8\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"9\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"8\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"9\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"8\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"9\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"8\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"9\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"8\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"9\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"6\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"7\" y=\"7\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"0\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"0\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"1\" width=\"2\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"2\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"14\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"15\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"15\" y=\"3\" width=\"2\" height=\"1\" fill=\"#4fc357\"/><rect x=\"16\" y=\"4\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"13\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"17\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"0\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"3\" width=\"4\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"6\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"19\" y=\"7\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"25\" y=\"0\" width=\"3\" height=\"1\" fill=\"#4fc357\"/><rect x=\"26\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"25\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"28\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"29\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"25\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"25\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"25\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"25\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"28\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"29\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"25\" y=\"6\" width=\"3\" height=\"1\" fill=\"#4fc357\"/><rect x=\"26\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"0\" width=\"4\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"35\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"35\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"3\" width=\"4\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"32\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"33\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"33\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"34\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"31\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"35\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"37\" y=\"0\" width=\"3\" height=\"1\" fill=\"#4fc357\"/><rect x=\"38\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"41\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"41\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"3\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"4\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"41\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"41\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"37\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"41\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"0\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"3\" width=\"4\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"43\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"0\" width=\"5\" height=\"1\" fill=\"#4fc357\"/><rect x=\"49\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"1\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"2\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"3\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"4\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"5\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"50\" y=\"6\" width=\"1\" height=\"1\" fill=\"#4fc357\"/><rect x=\"51\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/>\0a</svg>\0a")
;; [[/asset-data]]
)

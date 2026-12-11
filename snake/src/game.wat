;; Snake core — a 28x15 hedge maze of apples. Cells are packed x | (y << 8).
;; Linear memory layout (little-endian):
;;   0..1679     body ring buffer (420 x i32), tail at START .. head at END
;;   1680 START (i32)    1684 END (i32)      1688 COUNT (i32)
;;   1692 DIR (i32)      1696 PENDING (i32)  1700 FOOD (i32, packed)
;;   1704 SCORE (i32)    1708 ALIVE (i32)    1712 WON (i32)
;;   1716 ACC (f32)      1720 SEED (i32)
;;
;; Directions: 0 = up, 1 = right, 2 = down, 3 = left.
(module
  (memory (export "memory") 1)

  (global $start-addr i32 (i32.const 1680))
  (global $end-addr i32 (i32.const 1684))
  (global $count-addr i32 (i32.const 1688))
  (global $dir-addr i32 (i32.const 1692))
  (global $pending-addr i32 (i32.const 1696))
  (global $food-addr i32 (i32.const 1700))
  (global $score-addr i32 (i32.const 1704))
  (global $alive-addr i32 (i32.const 1708))
  (global $won-addr i32 (i32.const 1712))
  (global $acc-addr i32 (i32.const 1716))
  (global $seed-addr i32 (i32.const 1720))

  (global $cols i32 (i32.const 28))
  (global $rows i32 (i32.const 15))
  (global $cap i32 (i32.const 420))

  ;; deterministic LCG (same one Flappy Flyer uses)
  (func $rnd (result i32)
    (i32.store (global.get $seed-addr)
      (i32.add (i32.mul (i32.load (global.get $seed-addr)) (i32.const 1664525))
               (i32.const 1013904223)))
    (i32.shr_u (i32.load (global.get $seed-addr)) (i32.const 16)))

  ;; is (x, y) part of the snake? the tail cell is skipped when it will move away
  (func $occupied (param $x i32) (param $y i32) (param $skip-tail i32) (result i32)
    (local $i i32) (local $n i32) (local $idx i32) (local $c i32)
    (local.set $n (i32.load (global.get $count-addr)))
    ;; the tail cell (index 0) vacates this tick, so scanning starts after it
    (local.set $i (local.get $skip-tail))
    (block $done
      (loop $scan
        (br_if $done (i32.ge_s (local.get $i) (local.get $n)))
        (local.set $idx (i32.add (i32.load (global.get $start-addr)) (local.get $i)))
        (if (i32.ge_s (local.get $idx) (global.get $cap))
          (then (local.set $idx (i32.sub (local.get $idx) (global.get $cap)))))
        (local.set $c (i32.load (i32.mul (local.get $idx) (i32.const 4))))
        (if (i32.and (i32.eq (i32.and (local.get $c) (i32.const 255)) (local.get $x))
                     (i32.eq (i32.and (i32.shr_u (local.get $c) (i32.const 8)) (i32.const 255))
                             (local.get $y)))
          (then (return (i32.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $scan)))
    (i32.const 0))

  ;; drop an apple on a uniformly random free cell (no rejection loops)
  (func $spawn-food
    (local $free i32) (local $target i32) (local $x i32) (local $y i32)
    (local.set $free (i32.sub (global.get $cap) (i32.load (global.get $count-addr))))
    (if (i32.le_s (local.get $free) (i32.const 0)) (then (return)))
    (local.set $target (i32.rem_u (call $rnd) (local.get $free)))
    (block $done
      (loop $rows
        (br_if $done (i32.ge_s (local.get $y) (global.get $rows)))
        (local.set $x (i32.const 0))
        (loop $cols
          (if (i32.eqz (call $occupied (local.get $x) (local.get $y) (i32.const 0)))
            (then
              (if (i32.eqz (local.get $target))
                (then
                  (i32.store (global.get $food-addr)
                    (i32.or (local.get $x) (i32.shl (local.get $y) (i32.const 8))))
                  (br $done)))
              (local.set $target (i32.sub (local.get $target) (i32.const 1)))))
          (local.set $x (i32.add (local.get $x) (i32.const 1)))
          (br_if $cols (i32.lt_s (local.get $x) (global.get $cols))))
        (local.set $y (i32.add (local.get $y) (i32.const 1)))
        (br $rows))))

  ;; advance one cell: walls and your own body are fatal
  (func $step
    (local $d i32) (local $head i32) (local $hx i32) (local $hy i32)
    (local $nc i32) (local $eat i32) (local $end i32) (local $start i32)
    (local.set $d (i32.load (global.get $pending-addr)))
    (i32.store (global.get $dir-addr) (local.get $d))
    (local.set $head (i32.load (i32.mul (i32.load (global.get $end-addr)) (i32.const 4))))
    (local.set $hx (i32.and (local.get $head) (i32.const 255)))
    (local.set $hy (i32.and (i32.shr_u (local.get $head) (i32.const 8)) (i32.const 255)))
    (if (i32.eq (local.get $d) (i32.const 0)) (then (local.set $hy (i32.sub (local.get $hy) (i32.const 1)))))
    (if (i32.eq (local.get $d) (i32.const 1)) (then (local.set $hx (i32.add (local.get $hx) (i32.const 1)))))
    (if (i32.eq (local.get $d) (i32.const 2)) (then (local.set $hy (i32.add (local.get $hy) (i32.const 1)))))
    (if (i32.eq (local.get $d) (i32.const 3)) (then (local.set $hx (i32.sub (local.get $hx) (i32.const 1)))))
    (if (i32.or (i32.lt_s (local.get $hx) (i32.const 0))
                (i32.ge_s (local.get $hx) (global.get $cols)))
      (then (i32.store (global.get $alive-addr) (i32.const 0)) (return)))
    (if (i32.or (i32.lt_s (local.get $hy) (i32.const 0))
                (i32.ge_s (local.get $hy) (global.get $rows)))
      (then (i32.store (global.get $alive-addr) (i32.const 0)) (return)))
    (if (call $occupied (local.get $hx) (local.get $hy) (i32.const 1))
      (then (i32.store (global.get $alive-addr) (i32.const 0)) (return)))
    (local.set $nc (i32.or (local.get $hx) (i32.shl (local.get $hy) (i32.const 8))))
    (local.set $eat (i32.eq (local.get $nc) (i32.load (global.get $food-addr))))
    (local.set $end (i32.add (i32.load (global.get $end-addr)) (i32.const 1)))
    (if (i32.ge_s (local.get $end) (global.get $cap))
      (then (local.set $end (i32.sub (local.get $end) (global.get $cap)))))
    (i32.store (i32.mul (local.get $end) (i32.const 4)) (local.get $nc))
    (i32.store (global.get $end-addr) (local.get $end))
    (if (local.get $eat)
      (then
        (i32.store (global.get $count-addr)
          (i32.add (i32.load (global.get $count-addr)) (i32.const 1)))
        (i32.store (global.get $score-addr)
          (i32.add (i32.load (global.get $score-addr)) (i32.const 10)))
        (if (i32.ge_s (i32.load (global.get $count-addr)) (global.get $cap))
          (then
            (i32.store (global.get $won-addr) (i32.const 1))
            (i32.store (global.get $alive-addr) (i32.const 0)))
          (else (call $spawn-food))))
      (else
        (local.set $start (i32.add (i32.load (global.get $start-addr)) (i32.const 1)))
        (if (i32.ge_s (local.get $start) (global.get $cap))
          (then (local.set $start (i32.sub (local.get $start) (global.get $cap)))))
        (i32.store (global.get $start-addr) (local.get $start)))))

  (func (export "reset")
    ;; body starts at (4,7) (5,7) (6,7) heading right
    (i32.store (i32.const 0) (i32.or (i32.const 4) (i32.shl (i32.const 7) (i32.const 8))))
    (i32.store (i32.const 4) (i32.or (i32.const 5) (i32.shl (i32.const 7) (i32.const 8))))
    (i32.store (i32.const 8) (i32.or (i32.const 6) (i32.shl (i32.const 7) (i32.const 8))))
    (i32.store (global.get $start-addr) (i32.const 0))
    (i32.store (global.get $end-addr) (i32.const 2))
    (i32.store (global.get $count-addr) (i32.const 3))
    (i32.store (global.get $dir-addr) (i32.const 1))
    (i32.store (global.get $pending-addr) (i32.const 1))
    (i32.store (global.get $score-addr) (i32.const 0))
    (i32.store (global.get $alive-addr) (i32.const 1))
    (i32.store (global.get $won-addr) (i32.const 0))
    (f32.store (global.get $acc-addr) (f32.const 0))
    (i32.store (global.get $seed-addr) (i32.const 12345))
    (call $spawn-food))

  (func (export "turn") (param $d i32)
    (if (i32.eqz (i32.load (global.get $alive-addr))) (then (return)))
    ;; no 180s: reject the direction opposite to the one being travelled
    (if (i32.eq (local.get $d)
                (i32.rem_u (i32.add (i32.load (global.get $dir-addr)) (i32.const 2)) (i32.const 4)))
      (then (return)))
    (i32.store (global.get $pending-addr) (local.get $d)))

  ;; fixed-timestep: one cell every 0.15s, speeding up as the snake grows
  (func (export "update") (param $dt f32)
    (local $interval f32)
    (if (i32.eqz (i32.load (global.get $alive-addr))) (then (return)))
    (f32.store (global.get $acc-addr)
      (f32.add (f32.load (global.get $acc-addr)) (local.get $dt)))
    (local.set $interval
      (f32.max (f32.const 0.07)
               (f32.sub (f32.const 0.15)
                        (f32.mul (f32.sub (f32.convert_i32_s (i32.load (global.get $count-addr)))
                                          (f32.const 3))
                                 (f32.const 0.0008)))))
    (block $done
      (loop $tick
        (br_if $done (f32.lt (f32.load (global.get $acc-addr)) (local.get $interval)))
        (f32.store (global.get $acc-addr)
          (f32.sub (f32.load (global.get $acc-addr)) (local.get $interval)))
        (call $step)
        (br_if $done (i32.eqz (i32.load (global.get $alive-addr))))
        (br $tick))))

  (func (export "get_score") (result i32) (i32.load (global.get $score-addr)))
  (func (export "is_alive") (result i32) (i32.load (global.get $alive-addr)))
  (func (export "is_won") (result i32) (i32.load (global.get $won-addr)))
  (func (export "get_length") (result i32) (i32.load (global.get $count-addr)))
  (func (export "get_dir") (result i32) (i32.load (global.get $dir-addr)))
  (func (export "get_food") (result i32) (i32.load (global.get $food-addr)))
  (func (export "get_segment") (param $i i32) (result i32)
    (local $idx i32)
    (local.set $idx (i32.add (i32.load (global.get $start-addr)) (local.get $i)))
    (if (i32.ge_s (local.get $idx) (global.get $cap))
      (then (local.set $idx (i32.sub (local.get $idx) (global.get $cap)))))
    (i32.load (i32.mul (local.get $idx) (i32.const 4))))

  ;; Embedded art: i32 (ptr,len) directory at 4096, raw SVG bytes after it.
  ;; asset 0 segment ../assets/segment.svg
  ;; asset 1 head ../assets/head.svg
  ;; asset 2 apple ../assets/apple.svg
  ;; asset 3 tiles ../../assets/tiles.svg
  ;; asset 4 background ../../assets/background.svg
  ;; asset 5 title ../assets/title-apple-orchard.svg
  ;; [[asset-data]] generated by tools/embed_assets.py — do not edit
(data (i32.const 4096) "0\10\00\00\98\01\00\00\c8\11\00\00c\02\00\00+\14\00\008\02\00\00c\16\00\00\0b\02\00\00n\18\00\00\0e\06\00\00|\1e\00\00\a17\00\00<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"32\" viewBox=\"0 0 32 32\" shape-rendering=\"crispEdges\">\0a  <!-- Snake body segment: one chunky green scale block. -->\0a  <rect width=\"32\" height=\"32\" fill=\"#1f7a33\"/>\0a  <rect x=\"2\" y=\"2\" width=\"28\" height=\"28\" fill=\"#4fc357\"/>\0a  <rect x=\"4\" y=\"4\" width=\"10\" height=\"6\" fill=\"#7ee563\"/>\0a  <rect x=\"20\" y=\"22\" width=\"8\" height=\"6\" fill=\"#37a344\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"32\" viewBox=\"0 0 32 32\" shape-rendering=\"crispEdges\">\0a  <!-- Snake head, authored facing right; the game rotates it to match direction. -->\0a  <rect width=\"32\" height=\"32\" fill=\"#1f7a33\"/>\0a  <rect x=\"2\" y=\"2\" width=\"28\" height=\"28\" fill=\"#4fc357\"/>\0a  <rect x=\"4\" y=\"4\" width=\"10\" height=\"6\" fill=\"#7ee563\"/>\0a  <rect x=\"19\" y=\"7\" width=\"8\" height=\"8\" fill=\"#ffffff\"/>\0a  <rect x=\"23\" y=\"9\" width=\"4\" height=\"6\" fill=\"#10251d\"/>\0a  <rect x=\"29\" y=\"15\" width=\"3\" height=\"3\" fill=\"#ff5a4d\"/>\0a  <rect x=\"29\" y=\"19\" width=\"3\" height=\"2\" fill=\"#c22b1f\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"32\" viewBox=\"0 0 32 32\" shape-rendering=\"crispEdges\">\0a  <!-- The apple you eat. -->\0a  <rect x=\"14\" y=\"2\" width=\"3\" height=\"7\" fill=\"#6b4a1f\"/>\0a  <rect x=\"17\" y=\"3\" width=\"9\" height=\"5\" fill=\"#4fc357\"/>\0a  <rect x=\"17\" y=\"6\" width=\"9\" height=\"2\" fill=\"#37a344\"/>\0a  <rect x=\"5\" y=\"8\" width=\"22\" height=\"20\" fill=\"#7a1810\"/>\0a  <rect x=\"7\" y=\"10\" width=\"18\" height=\"16\" fill=\"#ff4f3f\"/>\0a  <rect x=\"9\" y=\"12\" width=\"5\" height=\"4\" fill=\"#ff9a8a\"/>\0a  <rect x=\"10\" y=\"23\" width=\"12\" height=\"2\" fill=\"#d63a2b\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 32\" shape-rendering=\"crispEdges\">\0a  <rect width=\"64\" height=\"32\" fill=\"#89502f\"/>\0a  <rect width=\"64\" height=\"8\" fill=\"#3e9c55\"/>\0a  <rect y=\"8\" width=\"64\" height=\"3\" fill=\"#79cf62\"/>\0a  <path d=\"M3 2h8v3H3zM19 1h6v4h-6zM39 2h9v3h-9zM55 1h5v4h-5z\" fill=\"#a5e879\"/>\0a  <path d=\"M7 16h8v5H7zM31 13h5v4h-5zM48 23h9v5h-9zM19 27h5v3h-5z\" fill=\"#70412c\"/>\0a  <path d=\"M16 11h3v5h-3zM42 18h4v4h-4zM59 12h3v5h-3z\" fill=\"#a96538\"/>\0a  <path d=\"M0 30h64v2H0z\" fill=\"#613b2b\"/>\0a</svg><svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 960 540\">\0a  <defs>\0a    <linearGradient id=\"sky\" x2=\"0\" y2=\"1\"><stop stop-color=\"#62b9eb\"/><stop offset=\"1\" stop-color=\"#d6f3d8\"/></linearGradient>\0a    <linearGradient id=\"hill\" x2=\"0\" y2=\"1\"><stop stop-color=\"#8dd39b\"/><stop offset=\"1\" stop-color=\"#4c9b76\"/></linearGradient>\0a  </defs>\0a  <rect width=\"960\" height=\"540\" fill=\"url(#sky)\"/>\0a  <circle cx=\"790\" cy=\"105\" r=\"49\" fill=\"#ffe99a\" opacity=\".95\"/>\0a  <circle cx=\"790\" cy=\"105\" r=\"63\" fill=\"#ffe99a\" opacity=\".16\"/>\0a  <g fill=\"#fff\" opacity=\".86\">\0a    <path d=\"M90 123c-2-19 13-33 31-33 7-23 42-26 54-5 24-6 43 9 43 29 18 2 25 28 5 35H108c-24-1-31-17-18-26z\"/>\0a    <path d=\"M540 177c-2-14 10-25 24-25 6-18 33-20 43-4 18-4 33 7 33 22 14 2 19 21 4 26H554c-18-1-23-13-14-19z\"/>\0a  </g>\0a  <g fill=\"#ffffff\" opacity=\".24\"><path d=\"M0 230l120-85 100 84 110-112 140 113 110-80 100 80 130-120 150 120v160H0z\"/></g>\0a  <path d=\"M0 360q110-160 230 0t240-10q110-140 240 0t250-5v195H0z\" fill=\"#77bd91\"/>\0a  <path d=\"M0 410q120-130 260-5t250-10q130-115 250 0t200-10v155H0z\" fill=\"url(#hill)\"/>\0a  <g fill=\"#367f5c\" opacity=\".72\">\0a    <path d=\"M65 384l16-54 16 54zM75 384l-4-31h20l-4 31z\"/>\0a    <path d=\"M355 402l20-66 20 66zM367 402l-5-38h26l-5 38z\"/>\0a    <path d=\"M680 386l18-58 18 58zM691 386l-5-33h24l-5 33z\"/>\0a    <path d=\"M875 400l17-55 17 55zM885 400l-4-32h22l-4 32z\"/>\0a  </g>\0a  <g fill=\"#e7f4bd\" opacity=\".45\"><circle cx=\"150\" cy=\"432\" r=\"5\"/><circle cx=\"480\" cy=\"455\" r=\"4\"/><circle cx=\"745\" cy=\"430\" r=\"5\"/><circle cx=\"920\" cy=\"460\" r=\"4\"/></g>\0a</svg><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"624\" height=\"64\" viewBox=\"0 0 78 8\" shape-rendering=\"crispEdges\">\0a  <!-- generated by tools/pixel_text.py -->\0a  <rect x=\"1\" y=\"0\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"2\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"5\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"3\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"4\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"5\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"5\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"1\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"5\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"0\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"11\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"11\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"3\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"7\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"0\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"17\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"17\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"3\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"13\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"0\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"6\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"19\" y=\"7\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"0\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"3\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"6\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"25\" y=\"7\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"37\" y=\"0\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"38\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"37\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"41\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"37\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"41\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"37\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"41\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"37\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"41\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"36\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"37\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"40\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"41\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"37\" y=\"6\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"38\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"0\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"46\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"47\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"46\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"47\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"3\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"44\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"45\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"45\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"46\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"43\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"46\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"47\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"49\" y=\"0\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"50\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"49\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"53\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"49\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"49\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"49\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"49\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"53\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"49\" y=\"6\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"50\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"0\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"0\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"3\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"4\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"55\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"59\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"61\" y=\"0\" width=\"3\" height=\"1\" fill=\"#7ee563\"/><rect x=\"62\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"65\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"65\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"3\" width=\"5\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"4\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"65\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"65\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"61\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"65\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"0\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"71\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"71\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"3\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"68\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"69\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"69\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"70\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"67\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"6\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"71\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"0\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"1\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"77\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"2\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"77\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"3\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"77\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"4\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"77\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"5\" width=\"1\" height=\"1\" fill=\"#7ee563\"/><rect x=\"77\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"6\" width=\"4\" height=\"1\" fill=\"#7ee563\"/><rect x=\"73\" y=\"7\" width=\"4\" height=\"1\" fill=\"#05080f\"/>\0a</svg>\0a")
;; [[/asset-data]]

  (func (export "get_asset_ptr") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 4096) (i32.mul (local.get $i) (i32.const 8)))))
  (func (export "get_asset_len") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 4100) (i32.mul (local.get $i) (i32.const 8))))))

;; Flappy Flyer core. All positions are canvas pixels; time is seconds.
;; Linear memory layout (little-endian):
;;   0..11   pipe x positions       (3 x f32)
;;   12..23  pipe gap-top positions (3 x f32)
;;   24..35  pipe scored flags      (3 x i32)
(module
  (memory (export "memory") 1)

  (global $bird-y (mut f32) (f32.const 220))
  (global $vy (mut f32) (f32.const 0))
  (global $scroll (mut f32) (f32.const 0))
  (global $dead (mut i32) (i32.const 0))
  (global $score (mut i32) (i32.const 0))
  (global $seed (mut i32) (i32.const 12345))

  ;; tuning constants
  (global $gravity f32 (f32.const 1500))
  (global $flap-vy f32 (f32.const -470))
  (global $max-fall f32 (f32.const 700))
  (global $bird-x f32 (f32.const 280))
  (global $bird-w f32 (f32.const 38))
  (global $bird-h f32 (f32.const 30))
  (global $ground-y f32 (f32.const 468))
  (global $pipe-w f32 (f32.const 76))
  (global $pipe-gap f32 (f32.const 160))
  (global $spacing f32 (f32.const 320))

  ;; deterministic LCG, one call per recycled pipe
  (func $rnd (result i32)
    (global.set $seed
      (i32.add (i32.mul (global.get $seed) (i32.const 1664525)) (i32.const 1013904223)))
    (i32.shr_u (global.get $seed) (i32.const 16)))

  ;; gap top between 70 and 238 so the gap always clears ground and ceiling
  (func $new-gap (result f32)
    (f32.add (f32.const 70)
             (f32.convert_i32_u (i32.rem_u (call $rnd) (i32.const 169)))))

  ;; 170 px/s, +5 per point, capped at 260
  (func $speed (result f32)
    (local $s f32)
    (local.set $s
      (f32.add (f32.const 170)
               (f32.mul (f32.convert_i32_s (global.get $score)) (f32.const 5))))
    (if (f32.gt (local.get $s) (f32.const 260))
      (then (local.set $s (f32.const 260))))
    (local.get $s))

  (func $pipe-addr (param $i i32) (result i32)
    (i32.mul (local.get $i) (i32.const 4)))
  (func $gap-addr (param $i i32) (result i32)
    (i32.add (i32.const 12) (i32.mul (local.get $i) (i32.const 4))))
  (func $flag-addr (param $i i32) (result i32)
    (i32.add (i32.const 24) (i32.mul (local.get $i) (i32.const 4))))

  ;; send a spent pipe past the right-most live pipe with a fresh gap
  (func $recycle (param $i i32)
    (local $j i32) (local $max f32)
    (local.set $max (f32.const -1000))
    (block $done
      (loop $scan
        (br_if $done (i32.ge_s (local.get $j) (i32.const 3)))
        (if (i32.ne (local.get $j) (local.get $i))
          (then
            (if (f32.gt (f32.load (call $pipe-addr (local.get $j))) (local.get $max))
              (then (local.set $max (f32.load (call $pipe-addr (local.get $j))))))))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $scan)))
    (f32.store (call $pipe-addr (local.get $i)) (f32.add (local.get $max) (global.get $spacing)))
    (f32.store (call $gap-addr (local.get $i)) (call $new-gap))
    (i32.store (call $flag-addr (local.get $i)) (i32.const 0)))

  (func $layout
    (f32.store (i32.const 0) (f32.const 1100))
    (f32.store (i32.const 4) (f32.const 1420))
    (f32.store (i32.const 8) (f32.const 1740))
    (f32.store (i32.const 12) (call $new-gap))
    (f32.store (i32.const 16) (call $new-gap))
    (f32.store (i32.const 20) (call $new-gap))
    (i32.store (i32.const 24) (i32.const 0))
    (i32.store (i32.const 28) (i32.const 0))
    (i32.store (i32.const 32) (i32.const 0)))

  (func (export "reset")
    (global.set $bird-y (f32.const 220))
    (global.set $vy (f32.const 0))
    (global.set $scroll (f32.const 0))
    (global.set $dead (i32.const 0))
    (global.set $score (i32.const 0))
    (global.set $seed (i32.const 12345))
    (call $layout))

  (func (export "flap")
    (if (i32.eqz (global.get $dead))
      (then (global.set $vy (global.get $flap-vy)))))

  (func (export "update") (param $dt f32)
    (local $i i32)
    (local $sp f32)
    (local $x f32)
    (local $gap f32)
    (if (global.get $dead) (then (return)))
    (local.set $sp (call $speed))
    (global.set $scroll (f32.add (global.get $scroll) (f32.mul (local.get $sp) (local.get $dt))))
    (global.set $vy (f32.add (global.get $vy) (f32.mul (global.get $gravity) (local.get $dt))))
    (if (f32.gt (global.get $vy) (global.get $max-fall))
      (then (global.set $vy (global.get $max-fall))))
    (global.set $bird-y (f32.add (global.get $bird-y) (f32.mul (global.get $vy) (local.get $dt))))
    (if (f32.lt (global.get $bird-y) (f32.const 0))
      (then
        (global.set $bird-y (f32.const 0))
        (if (f32.lt (global.get $vy) (f32.const 0))
          (then (global.set $vy (f32.const 0))))))
    (loop $pipes
      (local.set $x (f32.load (call $pipe-addr (local.get $i))))
      (local.set $x (f32.sub (local.get $x) (f32.mul (local.get $sp) (local.get $dt))))
      (f32.store (call $pipe-addr (local.get $i)) (local.get $x))
      (if (f32.lt (f32.add (local.get $x) (global.get $pipe-w)) (f32.const -8))
        (then
          (call $recycle (local.get $i))
          (local.set $x (f32.load (call $pipe-addr (local.get $i))))))
      ;; a pipe scores once its trailing edge clears the bird
      (if (i32.and (i32.eqz (i32.load (call $flag-addr (local.get $i))))
                   (f32.lt (f32.add (local.get $x) (global.get $pipe-w)) (global.get $bird-x)))
        (then
          (i32.store (call $flag-addr (local.get $i)) (i32.const 1))
          (global.set $score (i32.add (global.get $score) (i32.const 1)))))
      ;; bird box vs the two pipe segments
      (if (i32.and (f32.gt (f32.add (global.get $bird-x) (global.get $bird-w)) (local.get $x))
                   (f32.lt (global.get $bird-x) (f32.add (local.get $x) (global.get $pipe-w))))
        (then
          (local.set $gap (f32.load (call $gap-addr (local.get $i))))
          (if (i32.or (f32.lt (global.get $bird-y) (local.get $gap))
                      (f32.gt (f32.add (global.get $bird-y) (global.get $bird-h))
                              (f32.add (local.get $gap) (global.get $pipe-gap))))
            (then
              (global.set $dead (i32.const 1))
              (global.set $vy (f32.const 0))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $pipes (i32.lt_s (local.get $i) (i32.const 3))))
    (if (f32.ge (f32.add (global.get $bird-y) (global.get $bird-h)) (global.get $ground-y))
      (then
        (global.set $bird-y (f32.sub (global.get $ground-y) (global.get $bird-h)))
        (global.set $vy (f32.const 0))
        (global.set $dead (i32.const 1)))))

  (func (export "get_x") (result f32) (global.get $bird-x))
  (func (export "get_y") (result f32) (global.get $bird-y))
  (func (export "get_vy") (result f32) (global.get $vy))
  (func (export "get_scroll") (result f32) (global.get $scroll))
  (func (export "get_score") (result i32) (global.get $score))
  (func (export "is_dead") (result i32) (global.get $dead))
  (func (export "get_pipe_x") (param $i i32) (result f32)
    (f32.load (call $pipe-addr (local.get $i))))
  (func (export "get_gap_y") (param $i i32) (result f32)
    (f32.load (call $gap-addr (local.get $i))))

  ;; Embedded art: i32 (ptr,len) directory at 4096, raw SVG bytes after it.
  ;; asset 0 bird ../assets/bird.svg
  ;; asset 1 pipe ../assets/pipe.svg
  ;; asset 2 tiles ../../assets/tiles.svg
  ;; asset 3 background ../../assets/background.svg
  ;; asset 4 title ../assets/title-copper-canyon.svg
  ;; [[asset-data]] generated by tools/embed_assets.py — do not edit
(data (i32.const 4096) "(\10\00\00W\05\00\00\7f\15\00\00a\03\00\00\e0\18\00\00\0b\02\00\00\eb\1a\00\00\0e\06\00\00\f9 \00\00\d79\00\00<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"36\" viewBox=\"0 0 16 12\" shape-rendering=\"crispEdges\">\0a  <!-- Flappy Flyer \e2\80\94 chunky 16-bit bird, facing right. 1 unit = 3 px. -->\0a  <!-- tail -->\0a  <rect x=\"0\" y=\"4\" width=\"3\" height=\"4\" fill=\"#241a10\"/>\0a  <rect x=\"1\" y=\"5\" width=\"2\" height=\"2\" fill=\"#ffd23e\"/>\0a  <!-- body outline -->\0a  <g fill=\"#241a10\">\0a    <rect x=\"4\" y=\"1\" width=\"8\" height=\"1\"/>\0a    <rect x=\"3\" y=\"2\" width=\"10\" height=\"1\"/>\0a    <rect x=\"2\" y=\"3\" width=\"12\" height=\"6\"/>\0a    <rect x=\"3\" y=\"9\" width=\"9\" height=\"1\"/>\0a    <rect x=\"11\" y=\"5\" width=\"5\" height=\"3\"/>\0a    <rect x=\"12\" y=\"8\" width=\"4\" height=\"1\"/>\0a  </g>\0a  <!-- body -->\0a  <g fill=\"#ffd23e\">\0a    <rect x=\"4\" y=\"2\" width=\"8\" height=\"1\"/>\0a    <rect x=\"3\" y=\"3\" width=\"10\" height=\"4\"/>\0a    <rect x=\"4\" y=\"7\" width=\"8\" height=\"2\"/>\0a  </g>\0a  <!-- wing -->\0a  <rect x=\"4\" y=\"5\" width=\"5\" height=\"3\" fill=\"#f0a92b\"/>\0a  <rect x=\"4\" y=\"5\" width=\"5\" height=\"1\" fill=\"#e29a1f\"/>\0a  <!-- belly -->\0a  <rect x=\"8\" y=\"7\" width=\"4\" height=\"2\" fill=\"#fff6d8\"/>\0a  <!-- eye -->\0a  <rect x=\"9\" y=\"3\" width=\"3\" height=\"3\" fill=\"#ffffff\"/>\0a  <rect x=\"10\" y=\"4\" width=\"2\" height=\"2\" fill=\"#241a10\"/>\0a  <!-- beak -->\0a  <rect x=\"12\" y=\"6\" width=\"4\" height=\"1\" fill=\"#ff9f1c\"/>\0a  <rect x=\"12\" y=\"7\" width=\"4\" height=\"1\" fill=\"#ff8a1f\"/>\0a  <rect x=\"13\" y=\"8\" width=\"2\" height=\"1\" fill=\"#e06f10\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"76\" height=\"480\" viewBox=\"0 0 76 480\" shape-rendering=\"crispEdges\">\0a  <!-- Flappy Flyer pipe segment. The cap band (rows 0-33) belongs at the\0a       gap-facing end: the game draws it as-is for the lower pipe and\0a       vertically flipped for the upper pipe, cropping to the needed height. -->\0a  <rect x=\"4\" y=\"0\" width=\"68\" height=\"480\" fill=\"#58c93f\"/>\0a  <rect x=\"7\" y=\"0\" width=\"10\" height=\"480\" fill=\"#8fe86a\"/>\0a  <rect x=\"62\" y=\"0\" width=\"10\" height=\"480\" fill=\"#3a9c2b\"/>\0a  <rect x=\"0\" y=\"0\" width=\"4\" height=\"480\" fill=\"#14350f\"/>\0a  <rect x=\"72\" y=\"0\" width=\"4\" height=\"480\" fill=\"#14350f\"/>\0a  <!-- cap: top edge + divider -->\0a  <rect x=\"0\" y=\"0\" width=\"76\" height=\"4\" fill=\"#14350f\"/>\0a  <rect x=\"0\" y=\"30\" width=\"76\" height=\"4\" fill=\"#14350f\"/>\0a  <rect x=\"4\" y=\"4\" width=\"68\" height=\"2\" fill=\"#6fd94f\"/>\0a</svg>\0a<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 32\" shape-rendering=\"crispEdges\">\0a  <rect width=\"64\" height=\"32\" fill=\"#89502f\"/>\0a  <rect width=\"64\" height=\"8\" fill=\"#3e9c55\"/>\0a  <rect y=\"8\" width=\"64\" height=\"3\" fill=\"#79cf62\"/>\0a  <path d=\"M3 2h8v3H3zM19 1h6v4h-6zM39 2h9v3h-9zM55 1h5v4h-5z\" fill=\"#a5e879\"/>\0a  <path d=\"M7 16h8v5H7zM31 13h5v4h-5zM48 23h9v5h-9zM19 27h5v3h-5z\" fill=\"#70412c\"/>\0a  <path d=\"M16 11h3v5h-3zM42 18h4v4h-4zM59 12h3v5h-3z\" fill=\"#a96538\"/>\0a  <path d=\"M0 30h64v2H0z\" fill=\"#613b2b\"/>\0a</svg><svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 960 540\">\0a  <defs>\0a    <linearGradient id=\"sky\" x2=\"0\" y2=\"1\"><stop stop-color=\"#62b9eb\"/><stop offset=\"1\" stop-color=\"#d6f3d8\"/></linearGradient>\0a    <linearGradient id=\"hill\" x2=\"0\" y2=\"1\"><stop stop-color=\"#8dd39b\"/><stop offset=\"1\" stop-color=\"#4c9b76\"/></linearGradient>\0a  </defs>\0a  <rect width=\"960\" height=\"540\" fill=\"url(#sky)\"/>\0a  <circle cx=\"790\" cy=\"105\" r=\"49\" fill=\"#ffe99a\" opacity=\".95\"/>\0a  <circle cx=\"790\" cy=\"105\" r=\"63\" fill=\"#ffe99a\" opacity=\".16\"/>\0a  <g fill=\"#fff\" opacity=\".86\">\0a    <path d=\"M90 123c-2-19 13-33 31-33 7-23 42-26 54-5 24-6 43 9 43 29 18 2 25 28 5 35H108c-24-1-31-17-18-26z\"/>\0a    <path d=\"M540 177c-2-14 10-25 24-25 6-18 33-20 43-4 18-4 33 7 33 22 14 2 19 21 4 26H554c-18-1-23-13-14-19z\"/>\0a  </g>\0a  <g fill=\"#ffffff\" opacity=\".24\"><path d=\"M0 230l120-85 100 84 110-112 140 113 110-80 100 80 130-120 150 120v160H0z\"/></g>\0a  <path d=\"M0 360q110-160 230 0t240-10q110-140 240 0t250-5v195H0z\" fill=\"#77bd91\"/>\0a  <path d=\"M0 410q120-130 260-5t250-10q130-115 250 0t200-10v155H0z\" fill=\"url(#hill)\"/>\0a  <g fill=\"#367f5c\" opacity=\".72\">\0a    <path d=\"M65 384l16-54 16 54zM75 384l-4-31h20l-4 31z\"/>\0a    <path d=\"M355 402l20-66 20 66zM367 402l-5-38h26l-5 38z\"/>\0a    <path d=\"M680 386l18-58 18 58zM691 386l-5-33h24l-5 33z\"/>\0a    <path d=\"M875 400l17-55 17 55zM885 400l-4-32h22l-4 32z\"/>\0a  </g>\0a  <g fill=\"#e7f4bd\" opacity=\".45\"><circle cx=\"150\" cy=\"432\" r=\"5\"/><circle cx=\"480\" cy=\"455\" r=\"4\"/><circle cx=\"745\" cy=\"430\" r=\"5\"/><circle cx=\"920\" cy=\"460\" r=\"4\"/></g>\0a</svg><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"624\" height=\"64\" viewBox=\"0 0 78 8\" shape-rendering=\"crispEdges\">\0a  <!-- generated by tools/pixel_text.py -->\0a  <rect x=\"1\" y=\"0\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"2\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"1\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"5\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"1\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"1\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"1\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"0\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"1\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"4\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"5\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"1\" y=\"6\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"2\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"7\" y=\"0\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"8\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"7\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"11\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"7\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"11\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"7\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"11\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"7\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"11\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"6\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"7\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"10\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"11\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"7\" y=\"6\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"8\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"0\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"17\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"16\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"17\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"3\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"12\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"13\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"0\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"22\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"23\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"22\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"23\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"3\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"18\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"19\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"0\" width=\"5\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"1\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"3\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"24\" y=\"6\" width=\"5\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"25\" y=\"7\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"0\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"1\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"35\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"35\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"3\" width=\"4\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"4\" width=\"4\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"32\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"33\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"33\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"34\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"30\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"31\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"34\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"35\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"43\" y=\"0\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"44\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"43\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"46\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"47\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"43\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"43\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"43\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"42\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"43\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"46\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"47\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"43\" y=\"6\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"44\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"49\" y=\"0\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"50\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"53\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"53\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"3\" width=\"5\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"4\" width=\"5\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"53\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"53\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"48\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"49\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"52\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"53\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"1\" width=\"2\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"2\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"56\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"57\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"57\" y=\"3\" width=\"2\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"58\" y=\"4\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"54\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"55\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"58\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"59\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"61\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"65\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"60\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"61\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"64\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"65\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"61\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"62\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"63\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"64\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"62\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"63\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"62\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"63\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"62\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"63\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"62\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"63\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"67\" y=\"0\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"68\" y=\"1\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"67\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"71\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"67\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"71\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"67\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"71\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"67\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"71\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"66\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"67\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"70\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"71\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"67\" y=\"6\" width=\"3\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"68\" y=\"7\" width=\"3\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"0\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"1\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"1\" width=\"2\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"2\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"1\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"2\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"74\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"75\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"2\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"3\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"3\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"4\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"75\" y=\"3\" width=\"2\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"76\" y=\"4\" width=\"2\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"4\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"5\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"5\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"6\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"72\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"73\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/><rect x=\"76\" y=\"6\" width=\"1\" height=\"1\" fill=\"#ffd23e\"/><rect x=\"77\" y=\"7\" width=\"1\" height=\"1\" fill=\"#05080f\"/>\0a</svg>\0a")
;; [[/asset-data]]

  (func (export "get_asset_ptr") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 4096) (i32.mul (local.get $i) (i32.const 8)))))
  (func (export "get_asset_len") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 4100) (i32.mul (local.get $i) (i32.const 8))))))

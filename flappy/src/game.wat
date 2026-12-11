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
    (f32.load (call $gap-addr (local.get $i)))))

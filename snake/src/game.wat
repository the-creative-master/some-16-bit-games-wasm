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
    (i32.load (i32.mul (local.get $idx) (i32.const 4)))))

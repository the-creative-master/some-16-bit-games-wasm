/* Flappy Flyer core — readable reference for flappy/src/game.wat.
 * The checked-in flappy/src/game.wasm is built from the WAT with
 * `node tools/wat2wasm.js flappy/src/game.wat`.
 *
 * Memory layout (mirrored in game.wat):
 *   float pipe_x[3]      at offset 0
 *   float pipe_gap[3]    at offset 12   (gap top edge)
 *   int   pipe_scored[3] at offset 24
 */
static float bird_y = 220.0f, vy = 0.0f, scroll = 0.0f;
static int dead = 0, score = 0;
static unsigned seed = 12345u;
static const float gravity = 1500.0f, flap_vy = -470.0f, max_fall = 700.0f;
static const float bird_x = 280.0f, bird_w = 38.0f, bird_h = 30.0f;
static const float ground_y = 468.0f, pipe_w = 76.0f, pipe_gap = 160.0f, spacing = 320.0f;

static float *pipe_x = (float *)0;
static float *pipe_gap_top = (float *)12;
static int *pipe_scored = (int *)24;

static unsigned rnd(void){ seed = seed * 1664525u + 1013904223u; return seed >> 16; }
static float new_gap(void){ return 70.0f + (float)(rnd() % 169u); } /* 70..238 */
static float speed(void){
  float s = 170.0f + (float)score * 5.0f;
  return s > 260.0f ? 260.0f : s;
}

static void recycle(int i){
  float max = -1000.0f;
  for (int j = 0; j < 3; j++)
    if (j != i && pipe_x[j] > max) max = pipe_x[j];
  pipe_x[i] = max + spacing;
  pipe_gap_top[i] = new_gap();
  pipe_scored[i] = 0;
}

static void layout(void){
  pipe_x[0] = 1100.0f; pipe_x[1] = 1420.0f; pipe_x[2] = 1740.0f;
  pipe_gap_top[0] = new_gap();
  pipe_gap_top[1] = new_gap();
  pipe_gap_top[2] = new_gap();
  pipe_scored[0] = pipe_scored[1] = pipe_scored[2] = 0;
}

__attribute__((export_name("reset"))) void reset(void){
  bird_y = 220.0f; vy = 0.0f; scroll = 0.0f;
  dead = 0; score = 0; seed = 12345u;
  layout();
}

__attribute__((export_name("flap"))) void flap(void){
  if (!dead) vy = flap_vy;
}

__attribute__((export_name("update"))) void update(float dt){
  if (dead) return;
  float sp = speed();
  scroll += sp * dt;
  vy += gravity * dt;
  if (vy > max_fall) vy = max_fall;
  bird_y += vy * dt;
  if (bird_y < 0.0f){
    bird_y = 0.0f;
    if (vy < 0.0f) vy = 0.0f;
  }
  for (int i = 0; i < 3; i++){
    pipe_x[i] -= sp * dt;
    if (pipe_x[i] + pipe_w < -8.0f) recycle(i);
    if (!pipe_scored[i] && pipe_x[i] + pipe_w < bird_x){
      pipe_scored[i] = 1;
      score++;
    }
    if (bird_x + bird_w > pipe_x[i] && bird_x < pipe_x[i] + pipe_w){
      if (bird_y < pipe_gap_top[i] ||
          bird_y + bird_h > pipe_gap_top[i] + pipe_gap){
        dead = 1; vy = 0.0f;
      }
    }
  }
  if (bird_y + bird_h >= ground_y){
    bird_y = ground_y - bird_h;
    vy = 0.0f;
    dead = 1;
  }
}

__attribute__((export_name("get_x"))) float get_x(void){ return bird_x; }
__attribute__((export_name("get_y"))) float get_y(void){ return bird_y; }
__attribute__((export_name("get_vy"))) float get_vy(void){ return vy; }
__attribute__((export_name("get_scroll"))) float get_scroll(void){ return scroll; }
__attribute__((export_name("get_score"))) int get_score(void){ return score; }
__attribute__((export_name("is_dead"))) int is_dead(void){ return dead; }
__attribute__((export_name("get_pipe_x"))) float get_pipe_x(int i){ return pipe_x[i]; }
__attribute__((export_name("get_gap_y"))) float get_gap_y(int i){ return pipe_gap_top[i]; }

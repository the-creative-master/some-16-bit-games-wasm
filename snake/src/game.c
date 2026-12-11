/* Snake core — readable reference for snake/src/game.wat.
 * The checked-in snake/src/game.wasm is built from the WAT with
 * `node tools/wat2wasm.js snake/src/game.wat`.
 *
 * Memory layout (mirrored in game.wat), cells packed as x | (y << 8):
 *   int body[420] at offset 0  (ring buffer: tail at START .. head at END)
 *   START 1680, END 1684, COUNT 1688, DIR 1692, PENDING 1696, FOOD 1700,
 *   SCORE 1704, ALIVE 1708, WON 1712, ACC 1716 (float), SEED 1720
 */
#define COLS 28
#define ROWS 15
#define CAP (COLS * ROWS)

static int *body = (int *)0;
static int *start = (int *)1680, *end = (int *)1684, *count = (int *)1688;
static int *dir = (int *)1692, *pending = (int *)1696, *food = (int *)1700;
static int *score = (int *)1704, *alive = (int *)1708, *won = (int *)1712;
static float *acc = (float *)1716;
static int *seed = (int *)1720;

static int rnd(void){
  *seed = *seed * 1664525 + 1013904223;
  return (unsigned)*seed >> 16;
}

static int cell(int x, int y){ return x | (y << 8); }

static int occupied(int x, int y, int skip_tail){
  /* the tail cell (index 0) vacates this tick, so scanning starts after it */
  for (int i = skip_tail ? 1 : 0; i < *count; i++){
    int idx = *start + i;
    if (idx >= CAP) idx -= CAP;
    if ((body[idx] & 255) == x && ((body[idx] >> 8) & 255) == y) return 1;
  }
  return 0;
}

static void spawn_food(void){
  int free_cells = CAP - *count;
  if (free_cells <= 0) return;
  int target = rnd() % free_cells;
  for (int y = 0; y < ROWS; y++)
    for (int x = 0; x < COLS; x++)
      if (!occupied(x, y, 0)){
        if (target-- == 0){ *food = cell(x, y); return; }
      }
}

static void step(void){
  *dir = *pending;
  int head = body[*end];
  int hx = head & 255, hy = (head >> 8) & 255;
  if (*dir == 0) hy--;
  if (*dir == 1) hx++;
  if (*dir == 2) hy++;
  if (*dir == 3) hx--;
  if (hx < 0 || hx >= COLS || hy < 0 || hy >= ROWS){ *alive = 0; return; }
  if (occupied(hx, hy, 1)){ *alive = 0; return; }
  int eat = cell(hx, hy) == *food;
  int e = *end + 1;
  if (e >= CAP) e -= CAP;
  body[e] = cell(hx, hy);
  *end = e;
  if (eat){
    (*count)++;
    *score += 10;
    if (*count >= CAP){ *won = 1; *alive = 0; }
    else spawn_food();
  } else {
    int s = *start + 1;
    if (s >= CAP) s -= CAP;
    *start = s;
  }
}

__attribute__((export_name("reset"))) void reset(void){
  body[0] = cell(4, 7); body[1] = cell(5, 7); body[2] = cell(6, 7);
  *start = 0; *end = 2; *count = 3;
  *dir = 1; *pending = 1;
  *score = 0; *alive = 1; *won = 0;
  *acc = 0.0f;
  *seed = 12345;
  spawn_food();
}

__attribute__((export_name("turn"))) void turn(int d){
  if (!*alive) return;
  if (d == (*dir + 2) % 4) return; /* no 180-degree reversals */
  *pending = d;
}

__attribute__((export_name("update"))) void update(float dt){
  if (!*alive) return;
  *acc += dt;
  float interval = 0.15f - (float)(*count - 3) * 0.0008f;
  if (interval < 0.07f) interval = 0.07f;
  while (*acc >= interval){
    *acc -= interval;
    step();
    if (!*alive) return;
  }
}

__attribute__((export_name("get_score"))) int get_score(void){ return *score; }
__attribute__((export_name("is_alive"))) int is_alive(void){ return *alive; }
__attribute__((export_name("is_won"))) int is_won(void){ return *won; }
__attribute__((export_name("get_length"))) int get_length(void){ return *count; }
__attribute__((export_name("get_dir"))) int get_dir(void){ return *dir; }
__attribute__((export_name("get_food"))) int get_food(void){ return *food; }
__attribute__((export_name("get_segment"))) int get_segment(int i){
  int idx = *start + i;
  if (idx >= CAP) idx -= CAP;
  return body[idx];
}

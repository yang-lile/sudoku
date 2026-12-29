/* 出题：题族 + 编号 → 题目。
 * 这里连同随机数、回溯顺序一起决定了"编号对应哪道题"，改动必须增加 SDK_GEN_VERSION；
 * 新增题族时旧题族的结果必须一字不差。test/data/golden.txt 会锁定结果。
 * 规则变体的"从终盘长出规则"在 rules.c。 */
#include "internal.h"

void shuffled_cells(Rng *rng, int *order) {
  int i;
  for (i = 0; i < 81; i++) order[i] = i;
  for (i = 80; i > 0; i--) {
    int j = rng_int(rng, i + 1), tmp = order[i];
    order[i] = order[j];
    order[j] = tmp;
  }
}

/* cell 的第 k 个（上右下左）相邻格，出界返回 -1 */
static int neighbor(int cell, int k) {
  int r = cell / 9 + (k == 2) - (k == 0), c = cell % 9 + (k == 1) - (k == 3);
  return r < 0 || r > 8 || c < 0 || c > 8 ? -1 : r * 9 + c;
}

static int region_connected(const uint8_t *map, int id) {
  int stack[81], n = 0, seen = 0, total = 0, i, k;
  uint8_t mark[81] = {0};
  for (i = 0; i < 81; i++)
    if (map[i] == id) {
      if (!total) {
        stack[n++] = i;
        mark[i] = 1;
      }
      total++;
    }
  while (n) {
    int c = stack[--n];
    seen++;
    for (k = 0; k < 4; k++) {
      int q = neighbor(c, k);
      if (q >= 0 && map[q] == id && !mark[q]) {
        mark[q] = 1;
        stack[n++] = q;
      }
    }
  }
  return seen == total;
}

/* 锯齿宫：从 3×3 宫出发，反复在相邻两宫之间交换一格，保持连通 */
static void make_jigsaw(Rng *rng, uint8_t *layout) {
  int i, done = 0;
  memset(layout, 0, SDK_LAYOUT_SIZE);
  for (i = 0; i < 81; i++) layout[i] = (uint8_t)(i / 27 * 3 + i % 9 / 3);
  for (i = 0; i < 4000 && done < 40; i++) {
    int a = rng_int(rng, 81), b = neighbor(a, rng_int(rng, 4)), c = rng_int(rng, 81);
    int ra, rb;
    if (b < 0 || layout[a] == layout[b]) continue;
    ra = layout[a];
    rb = layout[b];
    if (layout[c] != rb) continue;
    layout[a] = (uint8_t)rb;
    layout[c] = (uint8_t)ra;
    if (region_connected(layout, ra) && region_connected(layout, rb)) {
      done++;
    } else {
      layout[a] = (uint8_t)ra;
      layout[c] = (uint8_t)rb;
    }
  }
}

/* 杀手笼子：随机生长，笼内数字不重复，大小 1..5 */
static void make_cages(Rng *rng, const uint8_t *sol, uint8_t *layout) {
  static const uint8_t sizes[20] = {2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 5, 5, 5};
  int order[81], i, id = 0;
  memset(layout, 0, SDK_LAYOUT_SIZE);
  memset(layout, 0xFF, 81);
  shuffled_cells(rng, order);
  for (i = 0; i < 81; i++) {
    int cells[5], n = 1, want = sizes[rng_int(rng, 20)], sum;
    unsigned used;
    if (layout[order[i]] != 0xFF) continue;
    cells[0] = order[i];
    layout[cells[0]] = (uint8_t)id;
    used = BIT(sol[cells[0]]);
    sum = sol[cells[0]];
    while (n < want) {
      int opt[20], m = 0, j, k;
      for (j = 0; j < n; j++)
        for (k = 0; k < 4; k++) {
          int q = neighbor(cells[j], k);
          if (q >= 0 && layout[q] == 0xFF && !(used & BIT(sol[q]))) opt[m++] = q;
        }
      if (!m) break;
      k = opt[rng_int(rng, m)];
      cells[n++] = k;
      layout[k] = (uint8_t)id;
      used |= BIT(sol[k]);
      sum += sol[k];
    }
    layout[81 + id++] = (uint8_t)sum;
  }
}

/* 挖空后保留的提示数范围（下限, 上限），每题在其中随机取一个目标，让同一题族里有松有紧 */
static const uint8_t kFloor[SDK_VARIANT_COUNT][2] = {
    [SDK_CLASSIC] = {22, 38},     [SDK_DIAGONAL] = {16, 34},   [SDK_WINDOKU] = {16, 34},
    [SDK_CENTERDOT] = {16, 36},   [SDK_ASTERISK] = {16, 36},   [SDK_PERCENT] = {16, 34},
    [SDK_JIGSAW] = {16, 34},      [SDK_KILLER] = {0, 6},       [SDK_ANTIKNIGHT] = {14, 32},
    [SDK_ANTIKING] = {14, 32},    [SDK_NONCONSEC] = {4, 28},   [SDK_ODDEVEN] = {12, 32},
    [SDK_KROPKI] = {6, 30},       [SDK_XV] = {10, 32},         [SDK_INEQUALITY] = {6, 30},
    [SDK_THERMO] = {6, 30},       [SDK_ARROW] = {8, 30},       [SDK_WHISPER] = {4, 28},
    [SDK_RENBAN] = {8, 30},       [SDK_SANDWICH] = {0, 24},    [SDK_LITTLEKILLER] = {8, 30},
};

int floor_high(int variant) { return kFloor[variant][1]; }

#define UNIQUE_NODES 20000L /* 判唯一时的搜索上限：锯齿、杀手 */
#define RULE_NODES 40000L   /* 规则变体（候选数推理弱，搜索更深） */

/* 挖空：从终盘出发，按随机顺序成对（中心对称）挖去，仍唯一解才保留挖去，直到剩 target 个。
 * max_nodes 非 0 时，判唯一的搜索超限也当作不唯一（保守，题目只会多留提示数）。 */
static void dig(const Topo *t, Rng *rng, uint8_t *puz, const uint8_t *sol, int target,
                long max_nodes) {
  int order[81], i, givens = 81;
  memcpy(puz, sol, 81);
  shuffled_cells(rng, order);
  for (i = 0; i < 81; i++) {
    int a = order[i], b = 80 - a, removed = a == b ? 1 : 2;
    if (!puz[a] || givens - removed < target) continue;
    puz[a] = 0;
    puz[b] = 0;
    if (solve_limited(t, puz, 2, 0, 0, max_nodes) == 1) {
      givens -= removed;
    } else {
      puz[a] = sol[a];
      puz[b] = sol[b];
    }
  }
}

/* 杀手：提示数很少，主要靠笼子。先随机放 target 个，有别的解就在两个解不同的格上补一个 */
static void make_killer(Rng *rng, Topo *t, uint8_t *puz, uint8_t *sol, uint8_t *layout,
                        int target) {
  int order[81], i;
  topo_build(t, SDK_CLASSIC, 0);
  solve_limited(t, 0, 1, sol, rng, 0);
  make_cages(rng, sol, layout);
  topo_build(t, SDK_KILLER, layout);
  shuffled_cells(rng, order);
  memset(puz, 0, 81);
  for (i = 0; i < target; i++) puz[order[i]] = sol[order[i]];
  /* 搜索超限时随机补 */
  for (;;) {
    BT bt;
    uint8_t first[81], last[81];
    const uint8_t *other = 0;
    bt_init(&bt, t, puz);
    bt.limit = 2;
    bt.sol = first;
    bt.last = last;
    bt.max_nodes = UNIQUE_NODES;
    bt_rec(&bt);
    if (bt.count == 1 && bt.nodes <= bt.max_nodes) break;
    if (bt.count > 0 && memcmp(first, sol, 81)) other = first;
    if (bt.count > 1 && !other) other = last;
    for (i = 0; i < 81; i++) {
      int c = order[i];
      if (puz[c] || (other && other[c] == sol[c])) continue;
      puz[c] = sol[c];
      break;
    }
  }
}

static void make_unique(int variant, Rng *rng, Topo *t, uint8_t *puz, uint8_t *sol,
                        uint8_t *layout) {
  int target = kFloor[variant][0] + rng_int(rng, kFloor[variant][1] - kFloor[variant][0] + 1);
  memset(layout, 0, SDK_LAYOUT_SIZE);
  if (variant >= SDK_ANTIKNIGHT) {
    rules_make(variant, rng, t, sol, layout);
    dig(t, rng, puz, sol, target, RULE_NODES);
    return;
  }
  if (variant == SDK_KILLER) {
    make_killer(rng, t, puz, sol, layout, target);
    return;
  }
  for (;;) {
    if (variant == SDK_JIGSAW) make_jigsaw(rng, layout);
    topo_build(t, variant, layout);
    /* 个别锯齿形状没有终盘或极难填满，换一个形状重来 */
    if (solve_limited(t, 0, 1, sol, rng, variant == SDK_JIGSAW ? 3000L : 0) == 1) break;
  }
  dig(t, rng, puz, sol, target, variant == SDK_JIGSAW ? UNIQUE_NODES : 0);
}

/* 随机摆放：每次挑一个空格，填一个不与已有数字直接冲突的数 */
static int make_random(Rng *rng, Topo *t, uint8_t *puz, uint8_t *sol) {
  BT b;
  int order[81], i, n = 0, target = 16 + rng_int(rng, 17);
  topo_build(t, SDK_CLASSIC, 0);
  bt_init(&b, t, 0);
  shuffled_cells(rng, order);
  for (i = 0; i < 81 && n < target; i++) {
    unsigned m = bt_cand(&b, order[i]);
    int k;
    if (!m) continue;
    for (k = rng_int(rng, pop16(m)); k > 0; k--) m &= m - 1;
    bt_put(&b, order[i], low_digit(m));
    n++;
  }
  memcpy(puz, b.g, 81);
  return count_solutions(t, puz, SDK_SOLUTION_CAP, sol);
}

int make_puzzle(int family, uint64_t number, Topo *t, uint8_t *puz, uint8_t *sol,
                       uint8_t *layout) {
  Rng rng;
  rng_seed(&rng, ((uint64_t)family << 40) ^ number);
  memset(sol, 0, 81);
  if (family == SDK_FAMILY_RANDOM) {
    memset(layout, 0, SDK_LAYOUT_SIZE);
    return make_random(&rng, t, puz, sol);
  }
  make_unique(family, &rng, t, puz, sol, layout);
  return 1;
}

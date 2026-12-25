/*
 * sudoku_core — 数独核心算法实现。接口说明见 sudoku_core.h。
 *
 * 结构：
 *   1. 拓扑（区域 / 同区格），支持带额外区域的变体
 *   2. 回溯求解器（数解的个数、随机终盘）
 *   3. 人工技巧引擎（25 种技巧，含链），用于提示和难度评估
 *   4. 出题器（题族 + 编号唯一确定一道题）
 *   5. 序列号编解码
 *   6. 对外接口
 */
#include "sudoku_core.h"

#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#define ALL 0x3FEu
#define BIT(d) (1u << (d))
#define NN 1458 /* 链图节点数：81 格 × 9 数 × 真/假 */
#define NODE(c, d, on) ((((c) * 9 + (d) - 1) << 1) | (on))
#define NODE_CELL(n) (((n) >> 1) / 9)
#define NODE_DIGIT(n) (((n) >> 1) % 9 + 1)
#define MAXK 96

static int pop16(unsigned v) {
  int n = 0;
  while (v) {
    v &= v - 1;
    n++;
  }
  return n;
}

/* 最低位的数字（v 非 0） */
static int low_digit(unsigned v) {
  int d = 0;
  while (!(v & 1u)) {
    v >>= 1;
    d++;
  }
  return d;
}

/* ───────────────────────── 1. 拓扑 ───────────────────────── */

typedef struct {
  uint64_t w[2];
} Bits;

static void bits_set(Bits *b, int i) { b->w[i >> 6] |= (uint64_t)1 << (i & 63); }
static int bits_get(const Bits *b, int i) {
  return (int)((b->w[i >> 6] >> (i & 63)) & 1u);
}

typedef struct {
  int variant, nh;
  uint8_t hc[SDK_MAX_HOUSES][9]; /* 每个区域的 9 个格 */
  uint8_t nch[81], ch[81][5];    /* 每个格所属的区域 */
  uint8_t np[81], peer[81][40];  /* 每个格的同区格 */
  Bits pb[81];
  /* 杀手：笼子 */
  int ncage;
  uint8_t cage[81], csz[81], csum[81], ccell[81][9];
  uint16_t cmb[512], cmb_at[10][47]; /* 按（个数, 和）归类的数字组合 */
} Topo;

static void topo_add(Topo *t, const uint8_t *cells) {
  memcpy(t->hc[t->nh++], cells, 9);
}

static void topo_add_box(Topo *t, int r0, int c0) {
  uint8_t c[9];
  int i;
  for (i = 0; i < 9; i++) c[i] = (uint8_t)((r0 + i / 3) * 9 + c0 + i % 3);
  topo_add(t, c);
}

/* 大小为 k、和为 s、且不含 used 中数字的所有组合的并集 */
static unsigned combo_union(const Topo *t, int k, int s, unsigned used) {
  unsigned u = 0;
  int i;
  if (k < 0 || k > 9 || s < 0 || s > 45) return 0;
  for (i = t->cmb_at[k][s]; i < t->cmb_at[k][s + 1]; i++)
    if (!(t->cmb[i] & used)) u |= t->cmb[i];
  return u;
}

static void topo_cages(Topo *t, const uint8_t *layout) {
  int k, s, m, c, n = 0;
  for (k = 0; k <= 9; k++)
    for (s = 0; s <= 45; s++) {
      t->cmb_at[k][s] = (uint16_t)n;
      for (m = 0; m < 512; m++) {
        int d, sum = 0;
        if (pop16((unsigned)m) != k) continue;
        for (d = 1; d <= 9; d++)
          if (m & (1 << (d - 1))) sum += d;
        if (sum == s) t->cmb[n++] = (uint16_t)(m << 1);
      }
      t->cmb_at[k][s + 1] = (uint16_t)n;
    }
  for (c = 0; c < 81; c++) {
    int id = layout[c] < 81 ? layout[c] : 80;
    t->cage[c] = (uint8_t)id;
    if (t->csz[id] < 9) t->ccell[id][t->csz[id]++] = (uint8_t)c;
    if (id >= t->ncage) t->ncage = id + 1;
  }
  memcpy(t->csum, layout + 81, 81);
}

static void topo_build(Topo *t, int variant, const uint8_t *layout) {
  static const uint8_t asterisk[9] = {13, 20, 24, 37, 40, 43, 56, 60, 67};
  uint8_t c[9];
  int i, j, h, k;
  memset(t, 0, sizeof *t);
  if (variant < 0 || variant >= SDK_VARIANT_COUNT) variant = SDK_CLASSIC;
  t->variant = variant;
  for (i = 0; i < 9; i++) {
    for (j = 0; j < 9; j++) c[j] = (uint8_t)(i * 9 + j);
    topo_add(t, c);
  }
  for (i = 0; i < 9; i++) {
    for (j = 0; j < 9; j++) c[j] = (uint8_t)(j * 9 + i);
    topo_add(t, c);
  }
  if (variant == SDK_JIGSAW && layout) {
    uint8_t rc[9][9];
    int rn[9] = {0};
    for (i = 0; i < 9; i++)
      for (j = 0; j < 9; j++) rc[i][j] = (uint8_t)(i * 9 + j);
    for (i = 0; i < 81; i++) {
      int id = layout[i] % 9;
      if (rn[id] < 9) rc[id][rn[id]++] = (uint8_t)i;
    }
    for (i = 0; i < 9; i++) topo_add(t, rc[i]);
  } else {
    for (i = 0; i < 9; i++) topo_add_box(t, i / 3 * 3, i % 3 * 3);
  }
  switch (variant) {
    case SDK_DIAGONAL:
      for (i = 0; i < 9; i++) c[i] = (uint8_t)(i * 10);
      topo_add(t, c);
      for (i = 0; i < 9; i++) c[i] = (uint8_t)(i * 8 + 8);
      topo_add(t, c);
      break;
    case SDK_WINDOKU:
      topo_add_box(t, 1, 1);
      topo_add_box(t, 1, 5);
      topo_add_box(t, 5, 1);
      topo_add_box(t, 5, 5);
      break;
    case SDK_CENTERDOT:
      for (i = 0; i < 9; i++) c[i] = (uint8_t)((1 + 3 * (i / 3)) * 9 + 1 + 3 * (i % 3));
      topo_add(t, c);
      break;
    case SDK_ASTERISK:
      topo_add(t, asterisk);
      break;
    case SDK_PERCENT:
      for (i = 0; i < 9; i++) c[i] = (uint8_t)(i * 8 + 8);
      topo_add(t, c);
      topo_add_box(t, 1, 1);
      topo_add_box(t, 5, 5);
      break;
    default:
      break;
  }
  for (h = 0; h < t->nh; h++)
    for (k = 0; k < 9; k++) {
      int cell = t->hc[h][k];
      t->ch[cell][t->nch[cell]++] = (uint8_t)h;
    }
  for (i = 0; i < 81; i++)
    for (k = 0; k < t->nch[i]; k++) {
      h = t->ch[i][k];
      for (j = 0; j < 9; j++) {
        int q = t->hc[h][j];
        if (q != i && !bits_get(&t->pb[i], q)) {
          bits_set(&t->pb[i], q);
          t->peer[i][t->np[i]++] = (uint8_t)q;
        }
      }
    }
  if (variant == SDK_KILLER && layout) {
    topo_cages(t, layout);
    for (i = 0; i < 81; i++)
      for (j = 0; j < t->csz[t->cage[i]]; j++) {
        int q = t->ccell[t->cage[i]][j];
        if (q != i && !bits_get(&t->pb[i], q)) {
          bits_set(&t->pb[i], q);
          t->peer[i][t->np[i]++] = (uint8_t)q;
        }
      }
  }
}

static int in_house(const Topo *t, int cell, int h) {
  int k;
  for (k = 0; k < t->nch[cell]; k++)
    if (t->ch[cell][k] == h) return 1;
  return 0;
}

/* ───────────────────────── 2. 回溯求解器 ───────────────────────── */

typedef struct {
  uint64_t s;
} Rng;

static void rng_seed(Rng *r, uint64_t seed) {
  uint64_t z = seed + 0x9E3779B97F4A7C15ULL;
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
  z ^= z >> 31;
  r->s = z ? z : 0x2545F4914F6CDD1DULL;
}

static uint64_t rng_next(Rng *r) {
  uint64_t x = r->s;
  x ^= x >> 12;
  x ^= x << 25;
  x ^= x >> 27;
  r->s = x;
  return x * 0x2545F4914F6CDD1DULL;
}

static int rng_int(Rng *r, int n) { return (int)((rng_next(r) >> 33) % (uint64_t)n); }

typedef struct {
  const Topo *t;
  uint8_t g[81];
  uint16_t used[SDK_MAX_HOUSES];
  uint16_t cused[81]; /* 杀手：笼内已用数字、剩余和、剩余格数 */
  int8_t csum[81], cleft[81];
  int count, limit;
  int prune; /* 计数时额外用排除法剪枝；出题时必须关闭，否则会改变题目 */
  long nodes, max_nodes; /* max_nodes 为 0 表示不限 */
  uint8_t *sol; /* 第一个解 */
  uint8_t *last; /* 最后找到的解（可为空） */
  Rng *rng;
} BT;

static unsigned bt_cand(const BT *b, int c) {
  unsigned u = 0;
  int k;
  for (k = 0; k < b->t->nch[c]; k++) u |= b->used[b->t->ch[c][k]];
  u = ALL & ~u;
  if (b->t->ncage && u) {
    int g = b->t->cage[c];
    u &= combo_union(b->t, b->cleft[g], b->csum[g], b->cused[g]);
  }
  return u;
}

static void bt_flip(BT *b, int c, int d, int sign) {
  int k;
  for (k = 0; k < b->t->nch[c]; k++) b->used[b->t->ch[c][k]] ^= (uint16_t)BIT(d);
  if (b->t->ncage) {
    int g = b->t->cage[c];
    b->cused[g] ^= (uint16_t)BIT(d);
    b->csum[g] = (int8_t)(b->csum[g] - sign * d);
    b->cleft[g] = (int8_t)(b->cleft[g] - sign);
  }
}

static void bt_put(BT *b, int c, int d) {
  b->g[c] = (uint8_t)d;
  bt_flip(b, c, d, 1);
}

static void bt_unput(BT *b, int c) {
  bt_flip(b, c, b->g[c], -1);
  b->g[c] = 0;
}

/* 载入盘面；给定数字自相冲突时返回 0 */
static int bt_init(BT *b, const Topo *t, const uint8_t *grid) {
  int c;
  memset(b, 0, sizeof *b);
  b->t = t;
  for (c = 0; c < t->ncage; c++) {
    if (t->csum[c] > 45) return 0;
    b->csum[c] = (int8_t)t->csum[c];
    b->cleft[c] = (int8_t)t->csz[c];
  }
  for (c = 0; c < 81; c++) {
    int d = grid ? grid[c] : 0;
    if (d < 0 || d > 9) return 0;
    if (d) {
      if (!(bt_cand(b, c) & BIT(d))) return 0;
      bt_put(b, c, d);
    }
  }
  return 1;
}

/* 找某个区域里只剩一个位置的数字，写入 cell 和 mask。
 * 返回 0 表示没有，1 表示找到，-1 表示有数字无处可放（此路不通） */
static int bt_hidden(const BT *b, const uint16_t *cand, int *cell, unsigned *mask) {
  int h, k, found = 0;
  for (h = 0; h < b->t->nh; h++) {
    unsigned once = 0, twice = 0, m;
    for (k = 0; k < 9; k++) {
      m = cand[b->t->hc[h][k]];
      twice |= once & m;
      once |= m;
    }
    if ((once | b->used[h]) != ALL) return -1;
    m = once & ~twice;
    if (!m || found) continue;
    m &= ~(m - 1);
    for (k = 0; k < 9; k++)
      if (cand[b->t->hc[h][k]] & m) *cell = b->t->hc[h][k];
    *mask = m;
    found = 1;
  }
  return found;
}

static void bt_rec(BT *b) {
  uint16_t cand[81];
  int c, best = -1, bestn = 10, i, n = 0;
  unsigned bm = 0;
  int ds[9];
  if (b->max_nodes && ++b->nodes > b->max_nodes) return;
  for (c = 0; c < 81; c++) {
    cand[c] = 0;
    if (!b->g[c]) {
      unsigned m = bt_cand(b, c);
      int k = pop16(m);
      cand[c] = (uint16_t)m;
      if (k < bestn) {
        best = c;
        bestn = k;
        bm = m;
        if (k <= 1) break;
      }
    }
  }
  if (best < 0) {
    if (b->count == 0 && b->sol) memcpy(b->sol, b->g, 81);
    if (b->last) memcpy(b->last, b->g, 81);
    b->count++;
    return;
  }
  if (bestn == 0) return;
  if (b->prune && bestn > 1) {
    int r = bt_hidden(b, cand, &best, &bm);
    if (r < 0) return;
  }
  for (i = 1; i <= 9; i++)
    if (bm & BIT(i)) ds[n++] = i;
  if (b->rng)
    for (i = n - 1; i > 0; i--) {
      int j = rng_int(b->rng, i + 1), tmp = ds[i];
      ds[i] = ds[j];
      ds[j] = tmp;
    }
  for (i = 0; i < n; i++) {
    bt_put(b, best, ds[i]);
    bt_rec(b);
    bt_unput(b, best);
    if (b->count >= b->limit) return;
    if (b->max_nodes && b->nodes > b->max_nodes) return;
  }
}

/* max_nodes 非 0 且搜索超限时返回 -1 */
static int solve_limited(const Topo *t, const uint8_t *grid, int limit, uint8_t *solution,
                         Rng *rng, long max_nodes) {
  BT b;
  if (!bt_init(&b, t, grid)) return 0;
  b.limit = limit < 1 ? 1 : limit;
  b.sol = solution;
  b.rng = rng;
  b.max_nodes = max_nodes;
  bt_rec(&b);
  if (max_nodes && b.nodes > max_nodes && b.count < b.limit) return -1;
  return b.count;
}

/* 数解的个数。结果与搜索顺序无关，所以可以放心剪枝 */
static int count_solutions(const Topo *t, const uint8_t *grid, int limit,
                           uint8_t *solution) {
  BT b;
  if (!bt_init(&b, t, grid)) return 0;
  b.limit = limit < 1 ? 1 : limit;
  b.sol = solution;
  b.prune = 1;
  bt_rec(&b);
  return b.count;
}

/* ───────────────────────── 3. 人工技巧引擎 ───────────────────────── */

typedef struct {
  const Topo *t;
  uint8_t g[81];
  uint16_t c[81];
} St;

typedef struct {
  int tech, cell, digit;
  int ne;
  uint8_t ec[81];
  uint16_t em[81];
  int nc;
  uint8_t cc[81];
  uint16_t cm[81];
  int nh;
  uint8_t hs[8];
  int nk;
  int16_t kc[MAXK];
  uint8_t kd[MAXK], ko[MAXK];
  /* 网：每个分支的假设、是否矛盾，以及推出结论所必需的事件 */
  int nb;
  uint8_t bc[9], bd[9], bdead[9], bn[9];
  int8_t ec_[9][MAXK], ed_[9][MAXK], ek_[9][MAXK], er_[9][MAXK];
} Hint;

static void h_reset(Hint *h, int tech) {
  h->tech = tech;
  h->cell = -1;
  h->digit = 0;
  h->ne = h->nc = h->nh = h->nk = h->nb = 0;
}

static void h_elim(Hint *h, int cell, unsigned mask) {
  int i;
  if (!mask) return;
  for (i = 0; i < h->ne; i++)
    if (h->ec[i] == cell) {
      h->em[i] |= (uint16_t)mask;
      return;
    }
  h->ec[h->ne] = (uint8_t)cell;
  h->em[h->ne++] = (uint16_t)mask;
}

static void h_cause(Hint *h, int cell, unsigned mask) {
  int i;
  for (i = 0; i < h->nc; i++)
    if (h->cc[i] == cell) {
      h->cm[i] |= (uint16_t)mask;
      return;
    }
  h->cc[h->nc] = (uint8_t)cell;
  h->cm[h->nc++] = (uint16_t)mask;
}

static void h_house(Hint *h, int hs) {
  int i;
  for (i = 0; i < h->nh; i++)
    if (h->hs[i] == hs) return;
  if (h->nh < 8) h->hs[h->nh++] = (uint8_t)hs;
}

static void h_chain(Hint *h, int cell, int d, int on) {
  if (h->nk >= MAXK) return;
  h->kc[h->nk] = (int16_t)cell;
  h->kd[h->nk] = (uint8_t)d;
  h->ko[h->nk++] = (uint8_t)on;
}

static void st_auto(St *s) {
  int c, k;
  for (c = 0; c < 81; c++) {
    unsigned m = ALL;
    if (s->g[c]) {
      s->c[c] = 0;
      continue;
    }
    for (k = 0; k < s->t->np[c]; k++) {
      int d = s->g[s->t->peer[c][k]];
      if (d) m &= ~BIT(d);
    }
    s->c[c] = (uint16_t)m;
  }
}

static void st_place(St *s, int c, int d) {
  int k;
  s->g[c] = (uint8_t)d;
  s->c[c] = 0;
  for (k = 0; k < s->t->np[c]; k++) s->c[s->t->peer[c][k]] &= (uint16_t)~BIT(d);
}

static void st_apply(St *s, const Hint *h) {
  int i;
  for (i = 0; i < h->ne; i++) s->c[h->ec[i]] &= (uint16_t)~h->em[i];
  if (h->cell >= 0) st_place(s, h->cell, h->digit);
}

/* 区域遍历顺序：先宫，再行、列，最后额外区域（宫内的观察对人最容易） */
static int house_order(int i) {
  if (i < 9) return 18 + i;
  if (i < 27) return i - 9;
  return i;
}

/* —— 多余候选数：候选数与同区域已填数字冲突 —— */
static int t_extra(const St *s, Hint *h) {
  int c, k;
  h_reset(h, SDK_T_EXTRA_CANDIDATE);
  for (c = 0; c < 81; c++) {
    unsigned bad = 0;
    if (s->g[c]) continue;
    for (k = 0; k < s->t->np[c]; k++) {
      int d = s->g[s->t->peer[c][k]];
      if (d) bad |= BIT(d);
    }
    h_elim(h, c, bad & s->c[c]);
  }
  return h->ne > 0;
}

/* —— 隐式唯一数：某数字在某区域只剩一个位置 —— */
static int t_hidden_single(const St *s, Hint *h) {
  const Topo *t = s->t;
  int i, k, d;
  for (i = 0; i < t->nh; i++) {
    int hh = house_order(i);
    unsigned placed = 0;
    for (k = 0; k < 9; k++)
      if (s->g[t->hc[hh][k]]) placed |= BIT(s->g[t->hc[hh][k]]);
    for (d = 1; d <= 9; d++) {
      int cnt = 0, last = -1;
      if (placed & BIT(d)) continue;
      for (k = 0; k < 9; k++) {
        int c = t->hc[hh][k];
        if (!s->g[c] && (s->c[c] & BIT(d))) {
          cnt++;
          last = c;
        }
      }
      if (cnt == 1) {
        h_reset(h, SDK_T_HIDDEN_SINGLE);
        h->cell = last;
        h->digit = d;
        h_house(h, hh);
        return 1;
      }
    }
  }
  return 0;
}

/* —— 显式唯一数：某格只剩一个候选数 —— */
static int t_naked_single(const St *s, Hint *h) {
  int c;
  for (c = 0; c < 81; c++)
    if (!s->g[c] && pop16(s->c[c]) == 1) {
      h_reset(h, SDK_T_NAKED_SINGLE);
      h->cell = c;
      h->digit = low_digit(s->c[c]);
      return 1;
    }
  return 0;
}

/* —— 区块摒除：区域 A 中某数字的所有位置都落在区域 B 内 —— */
static int t_locked(const St *s, Hint *h) {
  const Topo *t = s->t;
  int i, k, d, j;
  for (i = 0; i < t->nh; i++) {
    int ha = house_order(i);
    for (d = 1; d <= 9; d++) {
      int S[9], n = 0;
      for (k = 0; k < 9; k++) {
        int c = t->hc[ha][k];
        if (!s->g[c] && (s->c[c] & BIT(d))) S[n++] = c;
      }
      if (n < 2) continue;
      for (j = 0; j < t->nch[S[0]]; j++) {
        int hb = t->ch[S[0]][j], ok = 1;
        if (hb == ha) continue;
        for (k = 1; k < n && ok; k++) ok = in_house(t, S[k], hb);
        if (!ok) continue;
        h_reset(h, SDK_T_LOCKED);
        for (k = 0; k < 9; k++) {
          int q = t->hc[hb][k], m, inS = 0;
          for (m = 0; m < n; m++)
            if (S[m] == q) inS = 1;
          if (!inS && !s->g[q] && (s->c[q] & BIT(d))) h_elim(h, q, BIT(d));
        }
        if (h->ne) {
          for (k = 0; k < n; k++) h_cause(h, S[k], BIT(d));
          h_house(h, ha);
          h_house(h, hb);
          return 1;
        }
      }
    }
  }
  return 0;
}

/* —— 显式数组（数对 / 三链数 / 四链数） —— */
static int t_naked_subset(const St *s, Hint *h, int n) {
  static const int tech[5] = {0, 0, SDK_T_NAKED_PAIR, SDK_T_NAKED_TRIPLE,
                              SDK_T_NAKED_QUAD};
  const Topo *t = s->t;
  int i, k;
  unsigned mask;
  for (i = 0; i < t->nh; i++) {
    int hh = house_order(i), E[9], m = 0;
    for (k = 0; k < 9; k++) {
      int c = t->hc[hh][k];
      if (!s->g[c] && s->c[c]) E[m++] = c;
    }
    if (m <= n) continue;
    for (mask = 1; mask < (1u << m); mask++) {
      unsigned u = 0;
      if (pop16(mask) != n) continue;
      for (k = 0; k < m; k++)
        if (mask & (1u << k)) u |= s->c[E[k]];
      if (pop16(u) != n) continue;
      h_reset(h, tech[n]);
      for (k = 0; k < m; k++)
        if (!(mask & (1u << k))) h_elim(h, E[k], s->c[E[k]] & u);
      if (h->ne) {
        for (k = 0; k < m; k++)
          if (mask & (1u << k)) h_cause(h, E[k], s->c[E[k]]);
        h_house(h, hh);
        return 1;
      }
    }
  }
  return 0;
}

/* —— 隐式数组 —— */
static int t_hidden_subset(const St *s, Hint *h, int n) {
  static const int tech[5] = {0, 0, SDK_T_HIDDEN_PAIR, SDK_T_HIDDEN_TRIPLE,
                              SDK_T_HIDDEN_QUAD};
  const Topo *t = s->t;
  int i, k, d;
  unsigned mask;
  for (i = 0; i < t->nh; i++) {
    int hh = house_order(i), D[9], m = 0;
    unsigned pos[10];
    for (d = 1; d <= 9; d++) {
      pos[d] = 0;
      for (k = 0; k < 9; k++) {
        int c = t->hc[hh][k];
        if (!s->g[c] && (s->c[c] & BIT(d))) pos[d] |= 1u << k;
      }
      if (pos[d]) D[m++] = d;
    }
    if (m <= n) continue;
    for (mask = 1; mask < (1u << m); mask++) {
      unsigned up = 0, dm = 0;
      if (pop16(mask) != n) continue;
      for (k = 0; k < m; k++)
        if (mask & (1u << k)) {
          up |= pos[D[k]];
          dm |= BIT(D[k]);
        }
      if (pop16(up) != n) continue;
      h_reset(h, tech[n]);
      for (k = 0; k < 9; k++)
        if (up & (1u << k)) h_elim(h, t->hc[hh][k], s->c[t->hc[hh][k]] & ~dm);
      if (h->ne) {
        for (k = 0; k < 9; k++)
          if (up & (1u << k)) h_cause(h, t->hc[hh][k], s->c[t->hc[hh][k]] & dm);
        h_house(h, hh);
        return 1;
      }
    }
  }
  return 0;
}

/* —— 鱼（X 翼 / 剑鱼 / 水母）：n 行中某数字只出现在同样的 n 列，或反之 —— */
static int t_fish(const St *s, Hint *h, int n) {
  static const int tech[5] = {0, 0, SDK_T_XWING, SDK_T_SWORDFISH, SDK_T_JELLYFISH};
  int d, o, i, j;
  unsigned mask;
  for (d = 1; d <= 9; d++)
    for (o = 0; o < 2; o++) {
      unsigned line[9];
#define FCELL(a, b) (o ? (b) * 9 + (a) : (a) * 9 + (b))
      for (i = 0; i < 9; i++) {
        line[i] = 0;
        for (j = 0; j < 9; j++) {
          int c = FCELL(i, j);
          if (!s->g[c] && (s->c[c] & BIT(d))) line[i] |= 1u << j;
        }
      }
      for (mask = 1; mask < 512; mask++) {
        unsigned u = 0;
        int ok = 1;
        if (pop16(mask) != n) continue;
        for (i = 0; i < 9 && ok; i++)
          if (mask & (1u << i)) {
            int k = pop16(line[i]);
            if (k < 2 || k > n) ok = 0;
            u |= line[i];
          }
        if (!ok || pop16(u) != n) continue;
        h_reset(h, tech[n]);
        for (i = 0; i < 9; i++) {
          if (mask & (1u << i)) continue;
          for (j = 0; j < 9; j++)
            if ((u & (1u << j)) && (line[i] & (1u << j))) h_elim(h, FCELL(i, j), BIT(d));
        }
        if (h->ne) {
          for (i = 0; i < 9; i++)
            if (mask & (1u << i)) {
              h_house(h, o ? 9 + i : i);
              for (j = 0; j < 9; j++)
                if (line[i] & (1u << j)) h_cause(h, FCELL(i, j), BIT(d));
            }
          return 1;
        }
      }
#undef FCELL
    }
  return 0;
}

/* —— XY 翼 / XYZ 翼 —— */
static int t_wing(const St *s, Hint *h, int xyz) {
  const Topo *t = s->t;
  int p, ia, ib, q;
  for (p = 0; p < 81; p++) {
    unsigned cp = s->c[p];
    if (s->g[p] || pop16(cp) != (xyz ? 3 : 2)) continue;
    for (ia = 0; ia < t->np[p]; ia++) {
      int a = t->peer[p][ia];
      unsigned ca = s->c[a];
      if (s->g[a] || pop16(ca) != 2) continue;
      for (ib = ia + 1; ib < t->np[p]; ib++) {
        int b = t->peer[p][ib];
        unsigned cb = s->c[b], z;
        if (s->g[b] || pop16(cb) != 2 || ca == cb) continue;
        z = ca & cb;
        if (pop16(z) != 1) continue;
        if (xyz) {
          if ((ca | cb) != cp) continue;
        } else {
          if ((cp & z) || pop16(ca & cp) != 1 || pop16(cb & cp) != 1 ||
              pop16(ca | cb | cp) != 3)
            continue;
        }
        h_reset(h, xyz ? SDK_T_XYZWING : SDK_T_XYWING);
        for (q = 0; q < 81; q++) {
          if (q == p || q == a || q == b || s->g[q] || !(s->c[q] & z)) continue;
          if (!bits_get(&t->pb[q], a) || !bits_get(&t->pb[q], b)) continue;
          if (xyz && !bits_get(&t->pb[q], p)) continue;
          h_elim(h, q, z);
        }
        if (h->ne) {
          h_cause(h, p, cp);
          h_cause(h, a, ca);
          h_cause(h, b, cb);
          return 1;
        }
      }
    }
  }
  return 0;
}

/* —— 唯一矩形（1 型）：依赖"题目唯一解"，只在标准数独使用 —— */
static int t_unique_rect(const St *s, Hint *h) {
  int r1, r2, c1, c2, o, k;
  if (s->t->variant != SDK_CLASSIC) return 0;
  for (r1 = 0; r1 < 9; r1++)
    for (r2 = r1 + 1; r2 < 9; r2++)
      for (c1 = 0; c1 < 9; c1++)
        for (c2 = c1 + 1; c2 < 9; c2++) {
          int q[4];
          if ((r1 / 3 == r2 / 3) == (c1 / 3 == c2 / 3)) continue;
          q[0] = r1 * 9 + c1;
          q[1] = r1 * 9 + c2;
          q[2] = r2 * 9 + c1;
          q[3] = r2 * 9 + c2;
          if (s->g[q[0]] || s->g[q[1]] || s->g[q[2]] || s->g[q[3]]) continue;
          for (o = 0; o < 4; o++) {
            unsigned P = s->c[q[(o + 1) & 3]];
            int ok = pop16(P) == 2;
            for (k = 1; k < 4 && ok; k++) ok = s->c[q[(o + k) & 3]] == P;
            if (!ok || (s->c[q[o]] & P) != P || s->c[q[o]] == P) continue;
            h_reset(h, SDK_T_UNIQUE_RECT);
            h_elim(h, q[o], P);
            for (k = 1; k < 4; k++) h_cause(h, q[(o + k) & 3], P);
            return 1;
          }
        }
  return 0;
}

/* —— 全双值坟墓 +1：只有一格有三个候选数，其余空格全是双值 —— */
static int t_bug(const St *s, Hint *h) {
  const Topo *t = s->t;
  int c, x = -1, d, k, hh, target = 0;
  if (t->variant != SDK_CLASSIC) return 0;
  for (c = 0; c < 81; c++) {
    int n;
    if (s->g[c]) continue;
    n = pop16(s->c[c]);
    if (n == 2) continue;
    if (n != 3 || x >= 0) return 0;
    x = c;
  }
  if (x < 0) return 0;
  /* 严格判定：除了那一格所在的行、列、宫里目标数字出现三次外，
   * 每个区域里每个候选数都必须恰好出现两次。 */
  for (hh = 0; hh < t->nh; hh++)
    for (d = 1; d <= 9; d++) {
      int cnt = 0;
      for (k = 0; k < 9; k++) {
        int q = t->hc[hh][k];
        if (!s->g[q] && (s->c[q] & BIT(d))) cnt++;
      }
      if (cnt == 0 || cnt == 2) continue;
      if (cnt != 3 || !in_house(t, x, hh) || !(s->c[x] & BIT(d))) return 0;
      if (target && target != d) return 0;
      target = d;
    }
  if (!target) return 0;
  h_reset(h, SDK_T_BUG);
  h->cell = x;
  h->digit = target;
  h_cause(h, x, s->c[x]);
  return 1;
}

/* —— 笼子组合（杀手）——
 * cells 是一组互不相同的格，总和为 sum。枚举所有放得下的组合与排列，
 * 删掉任何排列都用不到的候选数。 */
static void cage_dfs(const St *s, const int *cells, int n, int i, unsigned left,
                     unsigned chosen, uint16_t *allowed, uint8_t *pick) {
  unsigned m;
  int k;
  if (i == n) {
    for (k = 0; k < n; k++) allowed[k] |= (uint16_t)BIT(pick[k]);
    return;
  }
  for (m = s->c[cells[i]] & left & ~chosen; m; m &= m - 1) {
    pick[i] = (uint8_t)low_digit(m);
    cage_dfs(s, cells, n, i + 1, left, chosen | BIT(pick[i]), allowed, pick);
  }
}

static int cage_reduce(const St *s, Hint *h, int tech, const uint8_t *cells, int n, int sum) {
  const Topo *t = s->t;
  int open[9], m = 0, i, k;
  unsigned used = 0;
  uint16_t allowed[9] = {0};
  uint8_t pick[9];
  for (i = 0; i < n; i++) {
    int d = s->g[cells[i]];
    if (d) {
      used |= BIT(d);
      sum -= d;
    } else {
      open[m++] = cells[i];
    }
  }
  if (m == 0 || m > 5 || sum < 0 || sum > 45) return 0;
  if (tech == SDK_T_CAGE) { /* 只看组合：哪些数字可能出现在笼子里 */
    unsigned u = combo_union(t, m, sum, used);
    for (i = 0; i < m; i++) allowed[i] = (uint16_t)u;
  } else {
    for (k = t->cmb_at[m][sum]; k < t->cmb_at[m][sum + 1]; k++)
      if (!(t->cmb[k] & used)) cage_dfs(s, open, m, 0, t->cmb[k], 0, allowed, pick);
  }
  h_reset(h, tech);
  for (i = 0; i < m; i++) h_elim(h, open[i], s->c[open[i]] & ~allowed[i]);
  if (!h->ne) return 0;
  for (i = 0; i < m; i++)
    if (s->c[open[i]] & allowed[i]) h_cause(h, open[i], s->c[open[i]] & allowed[i]);
  return 1;
}

static int t_cage(const St *s, Hint *h, int tech) {
  const Topo *t = s->t;
  int g;
  for (g = 0; g < t->ncage; g++)
    if (cage_reduce(s, h, tech, t->ccell[g], t->csz[g], t->csum[g])) return 1;
  return 0;
}

/* —— 45 法则（杀手）——每个行 / 列 / 宫的和是 45：
 * 减去完全落在里面的笼子，剩下的格构成一个"虚拟笼子"；
 * 若碰到它的笼子只多出一格，那一格的值也随之确定。 */
static int t_rule45(const St *s, Hint *h, int tech) {
  const Topo *t = s->t;
  int i, k, j;
  if (!t->ncage) return 0;
  for (i = 0; i < t->nh; i++) {
    int hh = house_order(i), open = 0, in_sum = 0, all_sum = 0, n = 0, out = 0, out_cell = -1;
    uint8_t rest[9];
    for (k = 0; k < 9; k++) {
      int c = t->hc[hh][k], g = t->cage[c], inside = 0, first = 1;
      for (j = 0; j < t->csz[g]; j++) {
        int q = t->ccell[g][j];
        if (!in_house(t, q, hh)) continue;
        inside++;
        if (q < c) first = 0;
      }
      if (inside != t->csz[g]) {
        rest[n++] = (uint8_t)c;
        open += !s->g[c];
      }
      if (!first) continue;
      all_sum += t->csum[g];
      if (inside == t->csz[g]) in_sum += t->csum[g];
      for (j = 0; j < t->csz[g]; j++)
        if (!in_house(t, t->ccell[g][j], hh)) {
          out++;
          out_cell = t->ccell[g][j];
        }
    }
    if ((tech == SDK_T_RULE45 ? open == 1 : open > 1) &&
        cage_reduce(s, h, tech, rest, n, 45 - in_sum)) {
      h_house(h, hh);
      return 1;
    }
    if (tech == SDK_T_RULE45 && out == 1 && !s->g[out_cell]) {
      int d = all_sum - 45;
      if (d < 1 || d > 9 || !(s->c[out_cell] & BIT(d))) continue;
      h_reset(h, SDK_T_RULE45);
      h_elim(h, out_cell, s->c[out_cell] & ~BIT(d));
      if (!h->ne) continue;
      h_cause(h, out_cell, BIT(d));
      h_house(h, hh);
      return 1;
    }
  }
  return 0;
}

/* —— 链 ——
 * 节点 = "某格的某候选数为真 / 为假"。
 *   真 → 假（弱链）：同格其他候选、同区域同数字
 *   假 → 真（强链）：双值格的另一个候选、区域内该数字仅剩的另一个位置
 * 从"a 为假"出发做广度优先搜索，到达"x 为真"说明 a、x 至少一个为真，
 * 于是同时被 a、x 排斥的候选都可以删掉。广度优先保证找到的是最短链。 */
enum { CH_X = 0, CH_XY = 1, CH_ALL = 2 };

typedef struct {
  const St *s;
  uint8_t cnt[SDK_MAX_HOUSES][10];
} CG;

static void cg_build(CG *g, const St *s) {
  int h, k, d;
  g->s = s;
  memset(g->cnt, 0, sizeof g->cnt);
  for (h = 0; h < s->t->nh; h++)
    for (k = 0; k < 9; k++) {
      int c = s->t->hc[h][k];
      if (s->g[c]) continue;
      for (d = 1; d <= 9; d++)
        if (s->c[c] & BIT(d)) g->cnt[h][d]++;
    }
}

static int cg_next(const CG *g, int mode, int node, int *out) {
  const St *s = g->s;
  const Topo *t = s->t;
  int c = NODE_CELL(node), d = NODE_DIGIT(node), n = 0, k, j;
  if (node & 1) {
    if (mode == CH_ALL)
      for (k = 1; k <= 9; k++)
        if (k != d && (s->c[c] & BIT(k))) out[n++] = NODE(c, k, 0);
    for (k = 0; k < t->np[c]; k++) {
      int p = t->peer[c][k];
      if (!s->g[p] && (s->c[p] & BIT(d))) out[n++] = NODE(p, d, 0);
    }
  } else {
    if (mode != CH_X && pop16(s->c[c]) == 2)
      out[n++] = NODE(c, low_digit(s->c[c] & ~BIT(d)), 1);
    if (mode != CH_XY)
      for (k = 0; k < t->nch[c]; k++) {
        int hh = t->ch[c][k];
        if (g->cnt[hh][d] != 2) continue;
        for (j = 0; j < 9; j++) {
          int q = t->hc[hh][j];
          if (q != c && !s->g[q] && (s->c[q] & BIT(d))) out[n++] = NODE(q, d, 1);
        }
      }
  }
  return n;
}

typedef struct {
  int16_t dist[NN], par[NN];
} Bfs;

static void bfs_run(const CG *g, int mode, int start, Bfs *b) {
  int16_t queue[NN];
  int qh = 0, qt = 0, nb[64], n, i;
  memset(b->dist, 0xFF, sizeof b->dist);
  b->dist[start] = 0;
  b->par[start] = -1;
  queue[qt++] = (int16_t)start;
  while (qh < qt) {
    int u = queue[qh++];
    n = cg_next(g, mode, u, nb);
    for (i = 0; i < n; i++)
      if (b->dist[nb[i]] < 0) {
        b->dist[nb[i]] = (int16_t)(b->dist[u] + 1);
        b->par[nb[i]] = (int16_t)u;
        queue[qt++] = (int16_t)nb[i];
      }
  }
}

/* a、x 至少一个为真时可做的删减 / 填数；h 为空时只返回是否有效果 */
static int chain_effect(const St *s, int ac, int ad, int xc, int xd, Hint *h) {
  const Topo *t = s->t;
  int n = 0, q;
  if (ac == xc && ad == xd) {
    if (h) {
      h->cell = ac;
      h->digit = ad;
    }
    return 1;
  }
  if (ac == xc) {
    unsigned m = s->c[ac] & ~(BIT(ad) | BIT(xd));
    if (m) {
      n++;
      if (h) h_elim(h, ac, m);
    }
  } else if (ad == xd) {
    for (q = 0; q < 81; q++) {
      if (q == ac || q == xc || s->g[q] || !(s->c[q] & BIT(ad))) continue;
      if (bits_get(&t->pb[q], ac) && bits_get(&t->pb[q], xc)) {
        n++;
        if (h) h_elim(h, q, BIT(ad));
      }
    }
  } else if (bits_get(&t->pb[ac], xc)) {
    if (s->c[xc] & BIT(ad)) {
      n++;
      if (h) h_elim(h, xc, BIT(ad));
    }
    if (s->c[ac] & BIT(xd)) {
      n++;
      if (h) h_elim(h, ac, BIT(xd));
    }
  }
  return n;
}

static void chain_path(const Bfs *b, int node, Hint *h) {
  int path[NN], n = 0, i;
  while (node >= 0 && n < NN) {
    path[n++] = node;
    node = b->par[node];
  }
  for (i = n - 1; i >= 0; i--) {
    h_chain(h, NODE_CELL(path[i]), NODE_DIGIT(path[i]), path[i] & 1);
    h_cause(h, NODE_CELL(path[i]), BIT(NODE_DIGIT(path[i])));
  }
}

static int t_chain(const St *s, Hint *h, int mode) {
  static const int tech[3] = {SDK_T_XCHAIN, SDK_T_XYCHAIN, SDK_T_AIC};
  CG g;
  Bfs b;
  int c, d, x, best = 0x7FFF, bs = -1, bx = -1;
  cg_build(&g, s);
  for (c = 0; c < 81; c++) {
    if (s->g[c]) continue;
    if (mode == CH_XY && pop16(s->c[c]) != 2) continue;
    for (d = 1; d <= 9; d++) {
      if (!(s->c[c] & BIT(d))) continue;
      bfs_run(&g, mode, NODE(c, d, 0), &b);
      for (x = 1; x < NN; x += 2) {
        if (b.dist[x] < 0 || b.dist[x] >= best) continue;
        if (chain_effect(s, c, d, NODE_CELL(x), NODE_DIGIT(x), 0)) {
          best = b.dist[x];
          bs = NODE(c, d, 0);
          bx = x;
        }
      }
    }
  }
  if (bs < 0) return 0;
  bfs_run(&g, mode, bs, &b);
  h_reset(h, tech[mode]);
  chain_effect(s, NODE_CELL(bs), NODE_DIGIT(bs), NODE_CELL(bx), NODE_DIGIT(bx), h);
  chain_path(&b, bx, h);
  return 1;
}

/* —— 强制链：假设 a 为真，同时推出"x 为真"和"x 为假"，矛盾，故 a 为假 —— */
static int t_forcing(const St *s, Hint *h) {
  CG g;
  Bfs b;
  int c, d, k, best = 0x7FFF, bs = -1, bk = -1;
  cg_build(&g, s);
  for (c = 0; c < 81; c++) {
    if (s->g[c]) continue;
    for (d = 1; d <= 9; d++) {
      if (!(s->c[c] & BIT(d))) continue;
      bfs_run(&g, CH_ALL, NODE(c, d, 1), &b);
      for (k = 0; k < NN; k += 2)
        if (b.dist[k] >= 0 && b.dist[k + 1] >= 0 && b.dist[k] + b.dist[k + 1] < best) {
          best = b.dist[k] + b.dist[k + 1];
          bs = NODE(c, d, 1);
          bk = k;
        }
    }
  }
  if (bs < 0) return 0;
  bfs_run(&g, CH_ALL, bs, &b);
  h_reset(h, SDK_T_FORCING);
  h_elim(h, NODE_CELL(bs), BIT(NODE_DIGIT(bs)));
  chain_path(&b, bk + 1, h);
  h_chain(h, -1, 0, 0);
  chain_path(&b, bk, h);
  return 1;
}

/* —— 网 ——
 * 假设某个候选数为真，然后反复应用"格里只剩一个候选数""数字在区域里只剩一个
 * 位置"，直到不动或出现矛盾。和静态的强弱链不同，传播会动态用上三选一以上的
 * 约束。每个事件都记下它依赖哪些更早的事件，最后只保留推出结论必需的那些。
 *   矛盾网：假设 a 为真推出矛盾 ⇒ a 为假
 *   格网：  一格的每个候选数分别假设，所有不矛盾的分支都推出的结论必然成立
 *   区域网：一个数字在区域里的每个位置分别假设，同上
 *   嵌套网：分支内部再对每个候选数做一层矛盾检验（深度 1） */
#define NET_EV 200
#define NET_ANT 6000
#define NET_DEEP_CAP 240

typedef struct {
  uint8_t cell, digit, kind;
  int8_t ref;
  uint16_t ant, nant;
} NetEv;

typedef struct {
  uint8_t g[81];
  uint16_t c[81];
  int16_t eb[81][10]; /* 候选数被哪个事件删掉；-1 表示分支开始时就不在 */
  int16_t pe[81];     /* 格被哪个事件填上 */
  int nev, nant, contra;
  NetEv ev[NET_EV];
  int16_t ant[NET_ANT];
  uint8_t mark[NET_EV];
} Br;

typedef struct {
  const St *s; /* 网开始时的盘面：所有分支共同的前提 */
  int depth;
} NetCtx;

static int br_event(Br *b, int cell, int d, int kind, int ref) {
  NetEv *e;
  if (b->nev >= NET_EV) return -1;
  e = &b->ev[b->nev];
  e->cell = (uint8_t)cell;
  e->digit = (uint8_t)d;
  e->kind = (uint8_t)kind;
  e->ref = (int8_t)ref;
  e->ant = (uint16_t)b->nant;
  e->nant = 0;
  return b->nev++;
}

static void br_ant(Br *b, int idx, int src) {
  if (src < 0 || b->nant >= NET_ANT) return;
  b->ant[b->nant++] = (int16_t)src;
  b->ev[idx].nant++;
}

static void br_place(Br *b, const Topo *t, int cell, int d, int idx) {
  int k;
  unsigned m;
  for (m = b->c[cell] & ~BIT(d); m; m &= m - 1) b->eb[cell][low_digit(m)] = (int16_t)idx;
  b->g[cell] = (uint8_t)d;
  b->c[cell] = 0;
  b->pe[cell] = (int16_t)idx;
  for (k = 0; k < t->np[cell]; k++) {
    int p = t->peer[cell][k];
    if (b->c[p] & BIT(d)) {
      b->c[p] &= (uint16_t)~BIT(d);
      b->eb[p][d] = (int16_t)idx;
    }
  }
}

/* 传播到不动为止。返回 0 表示出现矛盾，矛盾事件记在 contra */
static int br_propagate(Br *b, const NetCtx *x) {
  const Topo *t = x->s->t;
  const uint16_t *orig = x->s->c;
  int moved = 1, i, h, d, k, e;
  unsigned m;
  while (moved) {
    moved = 0;
    for (i = 0; i < 81; i++) {
      if (b->g[i]) continue;
      if (!b->c[i]) {
        if ((e = br_event(b, i, 0, SDK_EV_EMPTY, -1)) < 0) return 0;
        for (m = orig[i]; m; m &= m - 1) br_ant(b, e, b->eb[i][low_digit(m)]);
        b->contra = e;
        return 0;
      }
      if (pop16(b->c[i]) == 1) {
        d = low_digit(b->c[i]);
        if ((e = br_event(b, i, d, SDK_EV_NAKED, -1)) < 0) return 0;
        for (m = orig[i] & ~BIT(d); m; m &= m - 1) br_ant(b, e, b->eb[i][low_digit(m)]);
        br_place(b, t, i, d, e);
        moved = 1;
      }
    }
    for (h = 0; h < t->nh; h++)
      for (d = 1; d <= 9; d++) {
        int n = 0, at = -1, done = 0;
        for (k = 0; k < 9; k++) {
          int q = t->hc[h][k];
          if (b->g[q] == d) done = 1;
          else if (!b->g[q] && (b->c[q] & BIT(d))) n++, at = q;
        }
        if (done || n > 1) continue;
        if ((e = br_event(b, n ? at : 0, d, n ? SDK_EV_HIDDEN : SDK_EV_NOPLACE, h)) < 0) return 0;
        if (!n) b->ev[e].cell = 0xFF;
        for (k = 0; k < 9; k++) {
          int q = t->hc[h][k];
          if (q != at && (orig[q] & BIT(d))) br_ant(b, e, b->eb[q][d]);
        }
        if (!n) {
          b->contra = e;
          return 0;
        }
        br_place(b, t, at, d, e);
        moved = 1;
      }
  }
  return 1;
}

/* 标记推出 idx 所需的全部事件，返回个数 */
static int br_need(Br *b, int idx) {
  int stack[NET_EV], n = 0, count = 0, i;
  memset(b->mark, 0, (size_t)b->nev);
  stack[n++] = idx;
  b->mark[idx] = 1;
  while (n) {
    const NetEv *e = &b->ev[stack[--n]];
    count++;
    for (i = 0; i < e->nant; i++) {
      int a = b->ant[e->ant + i];
      if (!b->mark[a]) {
        b->mark[a] = 1;
        stack[n++] = a;
      }
    }
  }
  return count;
}

/* 深度 1：在分支里对每个候选数再假设一次，推出矛盾的就删掉。
 * 试探直接在分支上进行，结束后只恢复盘面部分（约 2 KB），不整体复制分支。 */
static int br_deepen(Br *b, const NetCtx *x) {
  uint8_t g[81];
  uint16_t c[81];
  int16_t eb[81][10], pe[81], need[NET_EV];
  int changed = 1, q, e;
  while (changed) {
    changed = 0;
    for (q = 0; q < 81; q++)
      for (e = 1; e <= 9; e++) {
        int base = b->nev, nant = b->nant, idx, i, nn = 0, dead;
        if (b->g[q] || !(b->c[q] & BIT(e))) continue;
        memcpy(g, b->g, sizeof g);
        memcpy(c, b->c, sizeof c);
        memcpy(eb, b->eb, sizeof eb);
        memcpy(pe, b->pe, sizeof pe);
        idx = br_event(b, q, e, SDK_EV_ASSUME, -1);
        if (idx < 0) return 1;
        br_place(b, x->s->t, q, e, idx);
        dead = !br_propagate(b, x) && b->contra >= 0;
        if (dead) {
          br_need(b, b->contra);
          for (i = 0; i < base; i++)
            if (b->mark[i]) need[nn++] = (int16_t)i;
        }
        memcpy(b->g, g, sizeof g);
        memcpy(b->c, c, sizeof c);
        memcpy(b->eb, eb, sizeof eb);
        memcpy(b->pe, pe, sizeof pe);
        b->nev = base;
        b->nant = nant;
        b->contra = -1;
        if (!dead) continue;
        if ((idx = br_event(b, q, e, SDK_EV_SUB, -1)) < 0) return 1;
        for (i = 0; i < nn; i++) br_ant(b, idx, need[i]);
        b->c[q] &= (uint16_t)~BIT(e);
        b->eb[q][e] = (int16_t)idx;
        changed = 1;
        if (!br_propagate(b, x)) return 0;
      }
  }
  return 1;
}

static void br_run(Br *b, const NetCtx *x, int cell, int d) {
  int idx;
  memcpy(b->g, x->s->g, 81);
  memcpy(b->c, x->s->c, sizeof b->c);
  memset(b->eb, 0xFF, sizeof b->eb);
  memset(b->pe, 0xFF, sizeof b->pe);
  b->nev = b->nant = 0;
  b->contra = -1;
  idx = br_event(b, cell, d, SDK_EV_ASSUME, -1);
  br_place(b, x->s->t, cell, d, idx);
  if (br_propagate(b, x) && x->depth) br_deepen(b, x);
}

/* 候选结论 */
typedef struct {
  int cost, cell, digit, place; /* place：1 填数，0 删数 */
  int tech, nb, house;
  int br[9];  /* 用到的分支 */
  int ev[9];  /* 每个分支里推出结论的事件 */
} NetPick;

/* 一组分支（同一格的各候选，或同一数字在区域内的各位置）能推出的最省事的结论 */
static void net_group(Br *brs, const int *ids, int n, int tech, int house, const St *s, NetPick *best) {
  int alive = 0, dead_cost = 0, i, y, v;
  for (i = 0; i < n; i++) {
    Br *b = &brs[ids[i]];
    if (b->contra >= 0) {
      int c = br_need(b, b->contra);
      if (c > MAXK) return;
      dead_cost += c;
    } else {
      alive++;
    }
  }
  if (alive < 2) return; /* 只剩一个分支时，矛盾网的结论更直接 */
  for (y = 0; y < 81; y++) {
    if (s->g[y]) continue;
    for (v = 1; v <= 9; v++) {
      int place, cost = dead_cost, ok = 1, ev[9];
      if (!(s->c[y] & BIT(v))) continue;
      /* 先看能否填数：所有活着的分支都在 y 填了 v */
      for (place = 1; place >= 0; place--) {
        cost = dead_cost;
        ok = 1;
        for (i = 0; i < n && ok; i++) {
          Br *b = &brs[ids[i]];
          int e;
          if (b->contra >= 0) {
            ev[i] = b->contra;
            continue;
          }
          e = place ? (b->g[y] == v ? b->pe[y] : -1) : b->eb[y][v];
          if (e < 0) {
            ok = 0;
            break;
          }
          ev[i] = e;
          e = br_need(b, e);
          if (e > MAXK) ok = 0;
          cost += e;
        }
        if (ok) break;
      }
      if (!ok || cost >= best->cost) continue;
      best->cost = cost;
      best->cell = y;
      best->digit = v;
      best->place = place;
      best->tech = tech;
      best->house = house;
      best->nb = n;
      for (i = 0; i < n; i++) {
        best->br[i] = ids[i];
        best->ev[i] = ev[i];
      }
    }
  }
}

static int t_net(const St *s, Hint *h, int depth) {
  const Topo *t = s->t;
  NetCtx x;
  NetPick best;
  Br *brs;
  int16_t at[81][10];
  int n = 0, c, d, i, k, hh;
  x.s = s;
  x.depth = depth;
  for (c = 0; c < 81; c++)
    if (!s->g[c]) n += pop16(s->c[c]);
  /* 嵌套网的代价约为候选数的平方，候选数太多时不做 */
  if (depth && n > NET_DEEP_CAP) return 0;
  if (!n || !(brs = (Br *)malloc(sizeof(Br) * (size_t)n))) return 0;
  memset(at, 0xFF, sizeof at);
  n = 0;
  for (c = 0; c < 81; c++)
    for (d = 1; d <= 9; d++)
      if (!s->g[c] && (s->c[c] & BIT(d))) {
        at[c][d] = (int16_t)n;
        br_run(&brs[n++], &x, c, d);
      }
  memset(&best, 0, sizeof best);
  best.cost = 0x7FFFFFFF;
  /* 矛盾网 */
  for (c = 0; c < 81; c++)
    for (d = 1; d <= 9; d++) {
      Br *b;
      int cost;
      if (at[c][d] < 0 || (b = &brs[at[c][d]])->contra < 0) continue;
      cost = br_need(b, b->contra);
      if (cost > MAXK || cost >= best.cost) continue;
      best.cost = cost;
      best.cell = c;
      best.digit = d;
      best.place = 0;
      best.tech = SDK_T_NET_CONTRA;
      best.house = -1;
      best.nb = 1;
      best.br[0] = at[c][d];
      best.ev[0] = b->contra;
    }
  /* 格网 */
  for (c = 0; c < 81; c++) {
    int ids[9], m = 0;
    for (d = 1; d <= 9; d++)
      if (at[c][d] >= 0) ids[m++] = at[c][d];
    if (m >= 2) net_group(brs, ids, m, SDK_T_CELL_NET, -1, s, &best);
  }
  /* 区域网 */
  for (hh = 0; hh < t->nh; hh++)
    for (d = 1; d <= 9; d++) {
      int ids[9], m = 0;
      for (k = 0; k < 9; k++) {
        int q = t->hc[hh][k];
        if (at[q][d] >= 0) ids[m++] = at[q][d];
      }
      if (m >= 2) net_group(brs, ids, m, SDK_T_UNIT_NET, hh, s, &best);
    }
  if (best.cost == 0x7FFFFFFF) {
    free(brs);
    return 0;
  }
  h_reset(h, depth ? SDK_T_DEEP_NET : best.tech);
  if (best.place) {
    h->cell = best.cell;
    h->digit = best.digit;
  } else {
    h_elim(h, best.cell, BIT(best.digit));
  }
  if (best.house >= 0) h_house(h, best.house);
  for (i = 0; i < best.nb; i++) {
    Br *b = &brs[best.br[i]];
    int e, m = 0;
    br_need(b, best.ev[i]);
    h->bc[i] = b->ev[0].cell;
    h->bd[i] = b->ev[0].digit;
    h->bdead[i] = (uint8_t)(b->contra >= 0);
    h_cause(h, b->ev[0].cell, BIT(b->ev[0].digit));
    for (e = 0; e < b->nev && m < MAXK; e++)
      if (b->mark[e]) {
        h->ec_[i][m] = (int8_t)(b->ev[e].cell == 0xFF ? -1 : b->ev[e].cell);
        h->ed_[i][m] = (int8_t)b->ev[e].digit;
        h->ek_[i][m] = (int8_t)b->ev[e].kind;
        h->er_[i][m] = b->ev[e].ref;
        m++;
      }
    h->bn[i] = (uint8_t)m;
  }
  h->nb = best.nb;
  free(brs);
  return 1;
}

/* 技巧 → 难度层级（1..5） */
static int tier_of(int tech) {
  switch (tech) {
    case SDK_T_EXTRA_CANDIDATE:
    case SDK_T_HIDDEN_SINGLE:
    case SDK_T_NAKED_SINGLE:
    case SDK_T_CAGE:
      return 1;
    case SDK_T_RULE45:
    case SDK_T_LOCKED:
    case SDK_T_NAKED_PAIR:
    case SDK_T_HIDDEN_PAIR:
      return 2;
    case SDK_T_CAGE_PERM:
    case SDK_T_NAKED_TRIPLE:
    case SDK_T_HIDDEN_TRIPLE:
    case SDK_T_NAKED_QUAD:
    case SDK_T_HIDDEN_QUAD:
    case SDK_T_XWING:
    case SDK_T_XYWING:
      return 3;
    case SDK_T_VIRTUAL_CAGE:
    case SDK_T_SWORDFISH:
    case SDK_T_JELLYFISH:
    case SDK_T_XYZWING:
    case SDK_T_UNIQUE_RECT:
    case SDK_T_BUG:
    case SDK_T_XCHAIN:
    case SDK_T_XYCHAIN:
      return 4;
    case SDK_T_NET_CONTRA:
    case SDK_T_CELL_NET:
    case SDK_T_UNIT_NET:
    case SDK_T_DEEP_NET:
      return 6;
    default:
      return 5;
  }
}

static const int16_t kWeight[SDK_T_COUNT] = {
    0, 0, 1, 2, 12, 15, 20, 30, 40, 50, 60, 45, 70, 90, 50, 60, 65, 65, 80, 85, 120, 160, 3, 10, 25, 55,
    200, 220, 220, 400};

/* 按由易到难的固定顺序找第一个命中的技巧；只尝试层级 ≤ max_tier 的 */
static int find_hint(const St *s, Hint *h, int max_tier) {
  if (t_extra(s, h)) return 1;
  if (t_hidden_single(s, h)) return 1;
  if (t_naked_single(s, h)) return 1;
  if (t_cage(s, h, SDK_T_CAGE)) return 1;
  if (max_tier < 2) return 0;
  if (t_rule45(s, h, SDK_T_RULE45)) return 1;
  if (t_locked(s, h)) return 1;
  if (t_naked_subset(s, h, 2)) return 1;
  if (t_hidden_subset(s, h, 2)) return 1;
  if (max_tier < 3) return 0;
  if (t_cage(s, h, SDK_T_CAGE_PERM)) return 1;
  if (t_naked_subset(s, h, 3)) return 1;
  if (t_hidden_subset(s, h, 3)) return 1;
  if (t_fish(s, h, 2)) return 1;
  if (t_wing(s, h, 0)) return 1;
  if (t_naked_subset(s, h, 4)) return 1;
  if (t_hidden_subset(s, h, 4)) return 1;
  if (max_tier < 4) return 0;
  if (t_rule45(s, h, SDK_T_VIRTUAL_CAGE)) return 1;
  if (t_wing(s, h, 1)) return 1;
  if (t_fish(s, h, 3)) return 1;
  if (t_unique_rect(s, h)) return 1;
  if (t_bug(s, h)) return 1;
  if (t_chain(s, h, CH_X)) return 1;
  if (t_chain(s, h, CH_XY)) return 1;
  if (t_fish(s, h, 4)) return 1;
  if (max_tier < 5) return 0;
  if (t_chain(s, h, CH_ALL)) return 1;
  if (t_forcing(s, h)) return 1;
  if (max_tier < 6) return 0;
  if (t_net(s, h, 0)) return 1;
  if (t_net(s, h, 1)) return 1;
  return 0;
}

/* 用技巧引擎把题解完。返回用到的最高层级；解不完返回 0。 */
static int grade_state(St *s, int max_tier, int32_t *info) {
  Hint h;
  int steps = 0, top = 1, hardest = 0, score = 0, c, left = 0;
  if (info) memset(info, 0, sizeof(int32_t) * (3 + SDK_T_COUNT));
  for (c = 0; c < 81; c++)
    if (!s->g[c]) left++;
  while (left > 0) {
    int tier;
    if (++steps > 4000 || !find_hint(s, &h, max_tier)) return 0;
    st_apply(s, &h);
    if (h.cell >= 0) left--;
    tier = tier_of(h.tech);
    if (tier > top) top = tier;
    if (kWeight[h.tech] > kWeight[hardest]) hardest = h.tech;
    score += kWeight[h.tech];
    if (info) info[3 + h.tech]++;
  }
  if (info) {
    info[0] = score;
    info[1] = hardest;
    info[2] = steps;
  }
  return top;
}

static int grade_grid(const Topo *t, const uint8_t *grid, int max_tier, int32_t *info) {
  St s;
  s.t = t;
  memcpy(s.g, grid, 81);
  st_auto(&s);
  return grade_state(&s, max_tier, info);
}

/* ───────────────────────── 4. 出题：题族 + 编号 → 题目 ─────────────────────────
 * 这一段连同随机数、回溯顺序一起决定了"编号对应哪道题"，
 * 改动必须增加 SDK_GEN_VERSION。test/golden_test.dart 会锁定结果。 */

static void shuffled_cells(Rng *rng, int *order) {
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

/* 各变体"最少保留多少个提示数"的随机区间，让同一题族里有松有紧 */
static const uint8_t kFloor[SDK_VARIANT_COUNT][2] = {
    {22, 38}, {16, 34}, {16, 34}, {16, 36}, {16, 36}, {16, 34}, {16, 34}, {0, 6}};

#define UNIQUE_NODES 20000L

static void make_unique(int variant, Rng *rng, Topo *t, uint8_t *puz, uint8_t *sol,
                        uint8_t *layout) {
  int order[81], i, givens;
  int target = kFloor[variant][0] + rng_int(rng, kFloor[variant][1] - kFloor[variant][0] + 1);
  memset(layout, 0, SDK_LAYOUT_SIZE);
  if (variant == SDK_KILLER) {
    topo_build(t, SDK_CLASSIC, 0);
    solve_limited(t, 0, 1, sol, rng, 0);
    make_cages(rng, sol, layout);
    topo_build(t, variant, layout);
    shuffled_cells(rng, order);
    memset(puz, 0, 81);
    for (i = 0; i < target; i++) puz[order[i]] = sol[order[i]];
    /* 还有别的解时，在两个解不同的格上补一个提示数；搜索超限则随机补 */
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
    return;
  }
  for (;;) {
    if (variant == SDK_JIGSAW) make_jigsaw(rng, layout);
    topo_build(t, variant, layout);
    /* 个别锯齿形状没有终盘或极难填满，换一个形状重来 */
    if (solve_limited(t, 0, 1, sol, rng, variant == SDK_JIGSAW ? 3000L : 0) == 1) break;
  }
  memcpy(puz, sol, 81);
  shuffled_cells(rng, order);
  givens = 81;
  for (i = 0; i < 81; i++) {
    int a = order[i], b = 80 - a, removed = a == b ? 1 : 2;
    if (!puz[a] || givens - removed < target) continue;
    puz[a] = 0;
    puz[b] = 0;
    if (solve_limited(t, puz, 2, 0, 0, variant == SDK_JIGSAW ? UNIQUE_NODES : 0) == 1) {
      givens -= removed;
    } else {
      puz[a] = sol[a];
      puz[b] = sol[b];
    }
  }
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

static int make_puzzle(int family, uint64_t number, Topo *t, uint8_t *puz, uint8_t *sol,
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

/* ───────────────────────── 5. 序列号 ───────────────────────── */

static const char kFamilyLetter[SDK_FAMILY_COUNT + 1] = "CDWMAPJKR";
/* Crockford base32：不含容易混淆的 I L O U */
static const char kB32[33] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/* 5 位校验：单个字符输错或相邻两个字符写反时基本都能发现 */
static unsigned serial_check(int family, uint64_t number) {
  uint64_t z = (number + 1) * 0x9E3779B97F4A7C15ULL + (uint64_t)family * 0xD1B54A32D192ED03ULL;
  z ^= z >> 32;
  z *= 0xBF58476D1CE4E5B9ULL;
  return (unsigned)(z >> 59);
}

static int valid_serial(int32_t family, uint64_t number) {
  return family >= 0 && family < SDK_FAMILY_COUNT && !(number >> SDK_NUMBER_BITS);
}

int32_t sdk_serial_encode(int32_t family, uint64_t number, char *out) {
  uint64_t v;
  int i, p = 0;
  if (!valid_serial(family, number)) return 0;
  v = (number << 5) | serial_check(family, number);
  out[p++] = kFamilyLetter[family];
  out[p++] = (char)('0' + SDK_GEN_VERSION);
  for (i = 0; i < 8; i++) {
    if (i % 4 == 0) out[p++] = '-';
    out[p++] = kB32[(v >> (35 - 5 * i)) & 31];
  }
  out[p] = 0;
  return 1;
}

int32_t sdk_serial_decode(const char *text, int32_t *family, uint64_t *number) {
  char s[10];
  int n = 0, i, k, fam = -1;
  uint64_t v = 0;
  for (; *text; text++) {
    char ch = *text;
    if (ch == '-' || ch == ' ') continue;
    if (n == 10) return 0;
    if (ch >= 'a' && ch <= 'z') ch = (char)(ch - 32);
    s[n++] = ch;
  }
  if (n != 10) return 0;
  for (i = 0; i < SDK_FAMILY_COUNT; i++)
    if (kFamilyLetter[i] == s[0]) fam = i;
  if (fam < 0 || s[1] < '0' || s[1] > '9') return 0;
  for (i = 2; i < 10; i++) {
    char ch = s[i] == 'O' ? '0' : s[i] == 'I' || s[i] == 'L' ? '1' : s[i];
    for (k = 0; k < 32 && kB32[k] != ch; k++) {
    }
    if (k == 32) return 0;
    v = v << 5 | (uint64_t)k;
  }
  if (s[1] != '0' + SDK_GEN_VERSION) return -1;
  if (serial_check(fam, v >> 5) != (v & 31)) return 0;
  *family = fam;
  *number = v >> 5;
  return 1;
}

/* ───────────────────────── 6. 对外接口 ───────────────────────── */

int32_t sdk_topology(int32_t variant, const uint8_t *layout, uint8_t *houses) {
  Topo t;
  topo_build(&t, variant, layout);
  if (houses) memcpy(houses, t.hc, (size_t)t.nh * 9);
  return t.nh;
}

int32_t sdk_count_solutions(int32_t variant, const uint8_t *layout, const uint8_t *grid,
                            int32_t limit, uint8_t *solution) {
  Topo t;
  topo_build(&t, variant, layout);
  return count_solutions(&t, grid, limit, solution);
}

int32_t sdk_conflicts(int32_t variant, const uint8_t *layout, const uint8_t *grid,
                      uint8_t *bad) {
  Topo t;
  uint8_t hit[81] = {0};
  int c, k, n = 0;
  topo_build(&t, variant, layout);
  for (c = 0; c < 81; c++)
    if (grid[c])
      for (k = 0; k < t.np[c] && !hit[c]; k++) hit[c] = grid[t.peer[c][k]] == grid[c];
  /* 笼子填满但和不对 */
  for (c = 0; c < t.ncage; c++) {
    int sum = 0, full = t.csz[c] > 0;
    for (k = 0; k < t.csz[c]; k++) {
      int d = grid[t.ccell[c][k]];
      sum += d;
      if (!d) full = 0;
    }
    if (full && sum != t.csum[c])
      for (k = 0; k < t.csz[c]; k++) hit[t.ccell[c][k]] = 1;
  }
  for (c = 0; c < 81; c++) n += hit[c];
  if (bad) memcpy(bad, hit, 81);
  return n;
}

void sdk_auto_candidates(int32_t variant, const uint8_t *layout, const uint8_t *grid,
                         uint16_t *cand) {
  Topo t;
  St s;
  topo_build(&t, variant, layout);
  s.t = &t;
  memcpy(s.g, grid, 81);
  st_auto(&s);
  memcpy(cand, s.c, sizeof s.c);
}

int32_t sdk_grade(int32_t variant, const uint8_t *layout, const uint8_t *grid, int32_t *info) {
  Topo t;
  topo_build(&t, variant, layout);
  if (info) memset(info, 0, sizeof(int32_t) * (3 + SDK_T_COUNT));
  if (count_solutions(&t, grid, 2, 0) != 1) return -1;
  return grade_grid(&t, grid, SDK_LEVEL_MAX, info);
}

int32_t sdk_make(int32_t family, uint64_t number, uint8_t *puzzle, uint8_t *solution,
                 uint8_t *layout) {
  Topo t;
  if (!valid_serial(family, number)) return -1;
  return make_puzzle(family, number, &t, puzzle, solution, layout);
}

int32_t sdk_find(int32_t family, int32_t level, uint64_t start, int32_t max_tries,
                 uint64_t *number, uint8_t *puzzle, uint8_t *solution, uint8_t *layout,
                 int32_t *info) {
  uint64_t mask = ((uint64_t)1 << SDK_NUMBER_BITS) - 1, best = start & mask;
  int i, c, bestdiff = 99, got = 0, need = 0;
  Topo t;
  if (family < 0 || family >= SDK_VARIANT_COUNT || level < 1 || level > SDK_LEVEL_MAX) return -1;
  /* 入门、初级希望题面松一些 */
  if (family != SDK_KILLER) need = level == 1 ? kFloor[family][1] - 4 : level == 2 ? kFloor[family][1] - 8 : 0;
  for (i = 0; i < max_tries && bestdiff; i++) {
    uint64_t n = (start + (uint64_t)i) & mask;
    int g, diff, givens = 0;
    make_puzzle(family, n, &t, puzzle, solution, layout);
    for (c = 0; c < 81; c++) givens += puzzle[c] != 0;
    /* 只需判断是否恰好为 level：用不超过 level 的技巧解不完就是更难 */
    g = grade_grid(&t, puzzle, level, 0);
    diff = g ? (level - g) * 2 : 3;
    if (diff == 0 && givens < need) diff = 1;
    if (diff < bestdiff) {
      bestdiff = diff;
      best = n;
    }
  }
  *number = best;
  make_puzzle(family, best, &t, puzzle, solution, layout);
  got = grade_grid(&t, puzzle, SDK_LEVEL_MAX, info);
  return got;
}

int32_t sdk_hint(int32_t variant, const uint8_t *layout, const uint8_t *grid,
                 const uint16_t *cand, int32_t *out, int32_t cap) {
  Topo t;
  St s;
  Hint h;
  int c, i, n = 0;
  topo_build(&t, variant, layout);
  s.t = &t;
  for (c = 0; c < 81; c++) {
    s.g[c] = grid[c];
    s.c[c] = (uint16_t)(grid[c] ? 0 : (cand[c] & ALL));
  }
  if (!find_hint(&s, &h, SDK_LEVEL_MAX)) return 0;
  {
    int need = 8 + 2 * h.ne + 2 * h.nc + h.nh + 3 * h.nk;
    for (i = 0; i < h.nb; i++) need += 4 + 4 * h.bn[i];
    if (cap < need) return 0;
  }
  out[n++] = h.tech;
  out[n++] = h.cell;
  out[n++] = h.digit;
  out[n++] = h.ne;
  out[n++] = h.nc;
  out[n++] = h.nh;
  out[n++] = h.nk;
  out[n++] = h.nb;
  for (i = 0; i < h.ne; i++) {
    out[n++] = h.ec[i];
    out[n++] = h.em[i];
  }
  for (i = 0; i < h.nc; i++) {
    out[n++] = h.cc[i];
    out[n++] = h.cm[i];
  }
  for (i = 0; i < h.nh; i++) out[n++] = h.hs[i];
  for (i = 0; i < h.nk; i++) {
    out[n++] = h.kc[i];
    out[n++] = h.kd[i];
    out[n++] = h.ko[i];
  }
  for (i = 0; i < h.nb; i++) {
    int k;
    out[n++] = h.bc[i];
    out[n++] = h.bd[i];
    out[n++] = h.bdead[i];
    out[n++] = h.bn[i];
    for (k = 0; k < h.bn[i]; k++) {
      out[n++] = h.ec_[i][k];
      out[n++] = h.ed_[i][k];
      out[n++] = h.ek_[i][k];
      out[n++] = h.er_[i][k];
    }
  }
  return n;
}

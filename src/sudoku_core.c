/*
 * sudoku_core — 数独核心算法实现。接口说明见 sudoku_core.h。
 *
 * 结构：
 *   1. 拓扑（区域 / 同区格），支持带额外区域的变体
 *   2. 回溯求解器（数解的个数、随机终盘）
 *   3. 人工技巧引擎（21 种技巧，含链），用于提示和难度评估
 *   4. 出题器（挖空保唯一解，并用技巧引擎把难度引导到目标等级）
 */
#include "sudoku_core.h"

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

static void topo_build(Topo *t, int variant) {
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
  for (i = 0; i < 9; i++) topo_add_box(t, i / 3 * 3, i % 3 * 3);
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
  int count, limit;
  uint8_t *sol;
  Rng *rng;
} BT;

static unsigned bt_cand(const BT *b, int c) {
  unsigned u = 0;
  int k;
  for (k = 0; k < b->t->nch[c]; k++) u |= b->used[b->t->ch[c][k]];
  return ALL & ~u;
}

static void bt_put(BT *b, int c, int d) {
  int k;
  b->g[c] = (uint8_t)d;
  for (k = 0; k < b->t->nch[c]; k++) b->used[b->t->ch[c][k]] ^= (uint16_t)BIT(d);
}

/* 载入盘面；给定数字自相冲突时返回 0 */
static int bt_init(BT *b, const Topo *t, const uint8_t *grid) {
  int c;
  memset(b, 0, sizeof *b);
  b->t = t;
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

static void bt_rec(BT *b) {
  int c, best = -1, bestn = 10, i, n = 0;
  unsigned bm = 0;
  int ds[9];
  for (c = 0; c < 81; c++) {
    if (!b->g[c]) {
      unsigned m = bt_cand(b, c);
      int k = pop16(m);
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
    b->count++;
    return;
  }
  if (bestn == 0) return;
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
    bt_put(b, best, ds[i]);
    b->g[best] = 0;
    if (b->count >= b->limit) return;
  }
}

static int count_solutions(const Topo *t, const uint8_t *grid, int limit,
                           uint8_t *solution, Rng *rng) {
  BT b;
  if (!bt_init(&b, t, grid)) return 0;
  b.limit = limit < 1 ? 1 : limit;
  b.sol = solution;
  b.rng = rng;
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
} Hint;

static void h_reset(Hint *h, int tech) {
  h->tech = tech;
  h->cell = -1;
  h->digit = 0;
  h->ne = h->nc = h->nh = h->nk = 0;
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

/* 技巧 → 难度层级（1..5） */
static int tier_of(int tech) {
  switch (tech) {
    case SDK_T_EXTRA_CANDIDATE:
    case SDK_T_HIDDEN_SINGLE:
    case SDK_T_NAKED_SINGLE:
      return 1;
    case SDK_T_LOCKED:
    case SDK_T_NAKED_PAIR:
    case SDK_T_HIDDEN_PAIR:
      return 2;
    case SDK_T_NAKED_TRIPLE:
    case SDK_T_HIDDEN_TRIPLE:
    case SDK_T_NAKED_QUAD:
    case SDK_T_HIDDEN_QUAD:
    case SDK_T_XWING:
    case SDK_T_XYWING:
      return 3;
    case SDK_T_SWORDFISH:
    case SDK_T_JELLYFISH:
    case SDK_T_XYZWING:
    case SDK_T_UNIQUE_RECT:
    case SDK_T_BUG:
    case SDK_T_XCHAIN:
    case SDK_T_XYCHAIN:
      return 4;
    default:
      return 5;
  }
}

static const int16_t kWeight[SDK_T_COUNT] = {
    0, 0, 1, 2, 12, 15, 20, 30, 40, 50, 60, 45, 70, 90, 50, 60, 65, 65, 80, 85, 120, 160};

/* 按由易到难的固定顺序找第一个命中的技巧；只尝试层级 ≤ max_tier 的 */
static int find_hint(const St *s, Hint *h, int max_tier) {
  if (t_extra(s, h)) return 1;
  if (t_hidden_single(s, h)) return 1;
  if (t_naked_single(s, h)) return 1;
  if (max_tier < 2) return 0;
  if (t_locked(s, h)) return 1;
  if (t_naked_subset(s, h, 2)) return 1;
  if (t_hidden_subset(s, h, 2)) return 1;
  if (max_tier < 3) return 0;
  if (t_naked_subset(s, h, 3)) return 1;
  if (t_hidden_subset(s, h, 3)) return 1;
  if (t_fish(s, h, 2)) return 1;
  if (t_wing(s, h, 0)) return 1;
  if (t_naked_subset(s, h, 4)) return 1;
  if (t_hidden_subset(s, h, 4)) return 1;
  if (max_tier < 4) return 0;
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

/* ───────────────────────── 4. 对外接口 ───────────────────────── */

int32_t sdk_topology(int32_t variant, uint8_t *houses) {
  Topo t;
  topo_build(&t, variant);
  if (houses) memcpy(houses, t.hc, (size_t)t.nh * 9);
  return t.nh;
}

int32_t sdk_count_solutions(int32_t variant, const uint8_t *grid, int32_t limit,
                            uint8_t *solution) {
  Topo t;
  topo_build(&t, variant);
  return count_solutions(&t, grid, limit, solution, 0);
}

int32_t sdk_conflicts(int32_t variant, const uint8_t *grid, uint8_t *bad) {
  Topo t;
  int c, k, n = 0;
  topo_build(&t, variant);
  for (c = 0; c < 81; c++) {
    int hit = 0;
    if (grid[c])
      for (k = 0; k < t.np[c] && !hit; k++) hit = grid[t.peer[c][k]] == grid[c];
    if (bad) bad[c] = (uint8_t)hit;
    n += hit;
  }
  return n;
}

void sdk_auto_candidates(int32_t variant, const uint8_t *grid, uint16_t *cand) {
  Topo t;
  St s;
  topo_build(&t, variant);
  s.t = &t;
  memcpy(s.g, grid, 81);
  st_auto(&s);
  memcpy(cand, s.c, sizeof s.c);
}

int32_t sdk_grade(int32_t variant, const uint8_t *grid, int32_t *info) {
  Topo t;
  topo_build(&t, variant);
  if (info) memset(info, 0, sizeof(int32_t) * (3 + SDK_T_COUNT));
  if (count_solutions(&t, grid, 2, 0, 0) != 1) return -1;
  return grade_grid(&t, grid, 5, info);
}

int32_t sdk_generate(int32_t variant, int32_t level, uint64_t seed, uint8_t *puzzle,
                     uint8_t *solution, int32_t *info) {
  /* 各等级保留的最少提示数区间：低等级不挖到极限，题面更友好 */
  static const int kMinGivens[6][2] = {{0, 0}, {36, 40}, {30, 34}, {26, 30}, {0, 0}, {0, 0}};
  Topo t;
  Rng rng;
  uint8_t sol[81], puz[81], bestp[81], bests[81];
  int attempt, best = 0, bestdiff = 99, max_attempts;
  topo_build(&t, variant);
  rng_seed(&rng, seed);
  if (level < 1) level = 1;
  if (level > 5) level = 5;
  max_attempts = level >= 4 ? 80 : 400;
  memset(bestp, 0, sizeof bestp);
  memset(bests, 0, sizeof bests);
  for (attempt = 1; attempt <= max_attempts; attempt++) {
    int order[81], i, givens = 81, got, diff;
    int floor_givens = kMinGivens[level][0] +
                       (kMinGivens[level][1] > kMinGivens[level][0]
                            ? rng_int(&rng, kMinGivens[level][1] - kMinGivens[level][0] + 1)
                            : 0);
    /* 多次没命中目标等级时逐步放宽提示数下限 */
    floor_givens -= (attempt - 1) / 20;
    if (floor_givens < 0) floor_givens = 0;
    if (count_solutions(&t, 0, 1, sol, &rng) < 1) continue;
    memcpy(puz, sol, 81);
    for (i = 0; i < 81; i++) order[i] = i;
    for (i = 80; i > 0; i--) {
      int j = rng_int(&rng, i + 1), tmp = order[i];
      order[i] = order[j];
      order[j] = tmp;
    }
    /* 中心对称地成对挖空；每挖一次都要求：仍是唯一解，且用不超过目标层级的
     * 技巧能解完。这样挖出来的题难度不会超过目标，也一定能给出完整提示。 */
    for (i = 0; i < 81; i++) {
      int a = order[i], b = 80 - a, removed;
      if (!puz[a]) continue;
      removed = a == b ? 1 : 2;
      if (givens - removed < floor_givens) continue;
      puz[a] = 0;
      puz[b] = 0;
      if (count_solutions(&t, puz, 2, 0, 0) == 1 && grade_grid(&t, puz, level, 0) > 0) {
        givens -= removed;
      } else {
        puz[a] = sol[a];
        puz[b] = sol[b];
      }
    }
    got = grade_grid(&t, puz, level, 0);
    diff = got > level ? got - level : level - got;
    if (got > 0 && diff < bestdiff) {
      bestdiff = diff;
      best = got;
      memcpy(bestp, puz, 81);
      memcpy(bests, sol, 81);
    }
    if (got == level) break;
  }
  if (attempt > max_attempts) attempt = max_attempts;
  memcpy(puzzle, bestp, 81);
  memcpy(solution, bests, 81);
  if (info) {
    grade_grid(&t, bestp, 5, info);
    info[3 + SDK_T_COUNT] = attempt;
  }
  return best;
}

int32_t sdk_hint(int32_t variant, const uint8_t *grid, const uint16_t *cand, int32_t *out,
                 int32_t cap) {
  Topo t;
  St s;
  Hint h;
  int c, i, n = 0;
  topo_build(&t, variant);
  s.t = &t;
  for (c = 0; c < 81; c++) {
    s.g[c] = grid[c];
    s.c[c] = (uint16_t)(grid[c] ? 0 : (cand[c] & ALL));
  }
  if (!find_hint(&s, &h, 5)) return 0;
  if (cap < 7 + 2 * h.ne + 2 * h.nc + h.nh + 3 * h.nk) return 0;
  out[n++] = h.tech;
  out[n++] = h.cell;
  out[n++] = h.digit;
  out[n++] = h.ne;
  out[n++] = h.nc;
  out[n++] = h.nh;
  out[n++] = h.nk;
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
  return n;
}

/*
 * 规则变体：标准规则之上再加一条规则（线、点、盘外提示）。
 *
 * 规则写在 layout 的规则清单里（格式见 sudoku_core.h 的 SDK_R_*），这里负责它的全部含义：
 *   - 解析：每种规则由 kKinds 表登记（格数范围、怎样拆成约束、多格可行性检查）
 *   - 约束：拆成三类，求解器和技巧引擎只认这三类
 *       单格限制   cell_mask（奇偶）
 *       二元关系   两格数字须满足一张 9×9 关系表（黑白点、XV、不等号、温度计、耳语、非连续）
 *       多格约束   整条规则的可行性检查（箭头、连号、三明治、小杀手）
 *     无马、无王不拆成约束，直接加为同区格（topo_add_peer）。
 *   - 规则排除技巧 t_rule、冲突检查 rules_conflicts
 *   - 出题：kVariants 表登记每个规则玩法怎样从终盘"长"出规则
 *
 * 新增一种规则：在 sudoku_core.h 加 SDK_R_* 和变体编号，在这里的 kKinds、kVariants 各加一行
 * 并写出对应函数；界面（Dart）和种子站网页（JS）各自补上绘制与说明。
 */
#include "internal.h"

/* ───────── 关系表 ───────── */

enum { REL_DIFF1, REL_RATIO2, REL_SUM, REL_GE, REL_FAR, REL_NOTCONS };

/* 两格分别填 x、y 时关系是否成立 */
static int rel_holds(int type, int k, int x, int y) {
  switch (type) {
    case REL_DIFF1: return x - y == 1 || y - x == 1;
    case REL_RATIO2: return x == 2 * y || y == 2 * x;
    case REL_SUM: return x + y == k;
    case REL_GE: return y - x >= k; /* 第二格至少比第一格大 k */
    case REL_FAR: return x - y >= 5 || y - x >= 5;
    default: return x - y != 1 && y - x != 1; /* REL_NOTCONS */
  }
}

/* 关系表去重：同一种关系只存一份。返回下标，表满返回 -1 */
static int rel_index(RuleSet *r, int type, int k) {
  int key = type * 16 + k, i, x, y;
  for (i = 0; i < r->nrel; i++)
    if (r->rel_key[i] == key) return i;
  if (r->nrel >= RULE_MAX_RELS) return -1;
  i = r->nrel++;
  r->rel_key[i] = (uint16_t)key;
  for (x = 1; x <= 9; x++)
    for (y = 1; y <= 9; y++)
      if (rel_holds(type, k, x, y)) {
        r->allow[i][0][x] |= (uint16_t)BIT(y);
        r->allow[i][1][y] |= (uint16_t)BIT(x);
        r->can[i][0] |= (uint16_t)BIT(x);
        r->can[i][1] |= (uint16_t)BIT(y);
      }
  return i;
}

static void add_pair(Topo *t, int a, int b, int type, int k, int item) {
  RuleSet *r = &t->rules;
  int rel = rel_index(r, type, k);
  RulePair *p;
  if (rel < 0 || a == b || r->npair >= RULE_MAX_PAIRS || r->cell_npairs[a] >= RULE_CELL_PAIRS ||
      r->cell_npairs[b] >= RULE_CELL_PAIRS) {
    r->invalid = 1;
    return;
  }
  p = &r->pair[r->npair];
  p->cell[0] = (uint8_t)a;
  p->cell[1] = (uint8_t)b;
  p->rel = (uint8_t)rel;
  p->item = (int16_t)item;
  r->cell_pairs[a][r->cell_npairs[a]++] = (uint16_t)(r->npair * 2);
  r->cell_pairs[b][r->cell_npairs[b]++] = (uint16_t)(r->npair * 2 + 1);
  r->npair++;
}

/* ───────── 多格约束的可行性 ─────────
 * 给定每格可填的数字，是否存在满足这条规则的填法。只看规则本身，
 * 不管格子之间是否同区（同区不重复由区域保证），所以只会放宽、不会误删。 */

typedef struct {
  uint64_t lo, hi;
} Sum128; /* 可达的和：bit k 表示能凑出 k（0..127） */

static Sum128 sum_add(Sum128 r, unsigned dom) {
  Sum128 o = {0, 0};
  int v;
  for (v = 1; v <= 9; v++)
    if (dom & BIT(v)) {
      o.lo |= r.lo << v;
      o.hi |= (r.hi << v) | (r.lo >> (64 - v));
    }
  return o;
}

static int sum_has(Sum128 r, int k) {
  if (k < 0) return 0;
  return k < 64 ? (int)((r.lo >> k) & 1u) : k < 128 ? (int)((r.hi >> (k - 64)) & 1u) : 0;
}

/* 箭头：圆圈（第一格）= 箭身之和 */
static int arrow_feasible(const RuleItem *it, const uint16_t *dom) {
  Sum128 r = {1, 0};
  int i;
  for (i = 1; i < it->n; i++) r = sum_add(r, dom[i]);
  for (i = 1; i <= 9; i++)
    if ((dom[0] & BIT(i)) && sum_has(r, i)) return 1;
  return 0;
}

/* 小杀手：各格之和 = a（数字可以重复） */
static int little_killer_feasible(const RuleItem *it, const uint16_t *dom) {
  Sum128 r = {1, 0};
  int i;
  for (i = 0; i < it->n; i++) r = sum_add(r, dom[i]);
  return sum_has(r, it->a);
}

/* 各格互不相同，且恰好用掉 win 里的数字（按已用数字集合做动态规划） */
static int renban_fit(const uint16_t *dom, int n, unsigned win) {
  uint8_t st[512], nx[512];
  int i, m, v;
  memset(st, 0, sizeof st);
  st[0] = 1;
  for (i = 0; i < n; i++) {
    memset(nx, 0, sizeof nx);
    for (m = 0; m < 512; m++) {
      unsigned can;
      if (!st[m]) continue;
      can = dom[i] & win & ~((unsigned)m << 1);
      for (v = 1; v <= 9; v++)
        if (can & BIT(v)) nx[m | (1 << (v - 1))] = 1;
    }
    memcpy(st, nx, sizeof st);
  }
  return st[(win >> 1) & 511];
}

/* 连号：n 格是一组连续数。逐个试起点，先用便宜的条件排除，再做匹配 */
static int renban_feasible(const RuleItem *it, const uint16_t *dom) {
  unsigned all = 0, fixed = 0;
  int n = it->n, i, s;
  for (i = 0; i < n; i++) {
    all |= dom[i];
    if (pop16(dom[i]) == 1) {
      if (fixed & dom[i]) return 0; /* 已定的两格重复 */
      fixed |= dom[i];
    }
  }
  for (s = 1; s + n - 1 <= 9; s++) {
    unsigned win = ((BIT(s + n) - 1) & ~(BIT(s) - 1)) & ALL;
    int ok = (all & win) == win && (fixed & ~win) == 0;
    for (i = 0; i < n && ok; i++) ok = (dom[i] & win) != 0;
    if (ok && (pop16(fixed) == n || renban_fit(dom, n, win))) return 1;
  }
  return 0;
}

/* 三明治：一整行（列）里 1 与 9 之间的和 = a。逐个试 1 和 9 的位置 */
static int sandwich_feasible(const RuleItem *it, const uint16_t *dom) {
  int p, q, i;
  for (p = 0; p < 9; p++) {
    if (!(dom[p] & BIT(1))) continue;
    for (q = 0; q < 9; q++) {
      int lo = p < q ? p : q, hi = p < q ? q : p, ok = q != p && (dom[q] & BIT(9));
      Sum128 r = {1, 0};
      for (i = 0; ok && i < 9; i++) {
        unsigned d = dom[i] & ~(BIT(1) | BIT(9));
        if (i == p || i == q) continue;
        if (!d) ok = 0;
        else if (i > lo && i < hi) r = sum_add(r, d);
      }
      if (ok && sum_has(r, it->a)) return 1;
    }
  }
  return 0;
}

/* ───────── 解析：怎样把一条规则拆成约束 ───────── */

static void apply_anti_knight(Topo *t, int id) {
  int a, b;
  (void)id;
  for (a = 0; a < 81; a++)
    for (b = 0; b < 81; b++) {
      int dr = a / 9 - b / 9, dc = a % 9 - b % 9;
      if (dr * dr + dc * dc == 5) topo_add_peer(t, a, b);
    }
}

static void apply_anti_king(Topo *t, int id) {
  int a, b;
  (void)id;
  for (a = 0; a < 81; a++)
    for (b = 0; b < 81; b++) {
      int dr = a / 9 - b / 9, dc = a % 9 - b % 9;
      if (dr * dr == 1 && dc * dc == 1) topo_add_peer(t, a, b);
    }
}

static void apply_nonconsecutive(Topo *t, int id) {
  int a;
  for (a = 0; a < 81; a++) {
    if (a % 9 < 8) add_pair(t, a, a + 1, REL_NOTCONS, 0, id);
    if (a < 72) add_pair(t, a, a + 9, REL_NOTCONS, 0, id);
  }
}

static void apply_parity(Topo *t, int id) {
  const RuleItem *it = &t->rules.item[id];
  t->rules.cell_mask[it->cells[0]] &= it->kind == SDK_R_ODD ? ODD_DIGITS : EVEN_DIGITS;
}

/* 两格之间的标记 */
static void apply_mark(Topo *t, int id) {
  const RuleItem *it = &t->rules.item[id];
  int type = REL_SUM, k = 0;
  switch (it->kind) {
    case SDK_R_WHITE: type = REL_DIFF1; break;
    case SDK_R_BLACK: type = REL_RATIO2; break;
    case SDK_R_X: k = 10; break;
    case SDK_R_V: k = 5; break;
    default: type = REL_GE, k = 1; break; /* SDK_R_LESS：第一格 < 第二格 */
  }
  add_pair(t, it->cells[0], it->cells[1], type, k, id);
}

/* 温度计：拆成两两之间"后面至少大出距离"，比只看相邻两格更强 */
static void apply_thermo(Topo *t, int id) {
  const RuleItem *it = &t->rules.item[id];
  int i, j;
  for (i = 0; i < it->n; i++)
    for (j = i + 1; j < it->n; j++) add_pair(t, it->cells[i], it->cells[j], REL_GE, j - i, id);
}

static void apply_whisper(Topo *t, int id) {
  const RuleItem *it = &t->rules.item[id];
  int i;
  for (i = 0; i + 1 < it->n; i++) add_pair(t, it->cells[i], it->cells[i + 1], REL_FAR, 0, id);
}

/* 多格约束：登记到涉及的每一格，求解器填数后据此检查 */
static void apply_multi(Topo *t, int id) {
  RuleSet *r = &t->rules;
  RuleItem *it = &r->item[id];
  int i;
  it->multi = 1;
  for (i = 0; i < it->n; i++) {
    int c = it->cells[i];
    if (r->cell_nmulti[c] >= RULE_CELL_MULTI) {
      r->invalid = 1;
      continue;
    }
    r->cell_multi[c][r->cell_nmulti[c]++] = (uint8_t)id;
  }
}

typedef struct {
  uint8_t min_n, max_n;                                       /* 格数范围 */
  void (*apply)(Topo *t, int id);                             /* 拆成约束 */
  int (*feasible)(const RuleItem *it, const uint16_t *dom);   /* 多格约束；没有则为空 */
} RuleKindDef;

static const RuleKindDef kKinds[SDK_R_KIND_COUNT] = {
    [SDK_R_ANTIKNIGHT] = {0, 0, apply_anti_knight, 0},
    [SDK_R_ANTIKING] = {0, 0, apply_anti_king, 0},
    [SDK_R_NONCONSEC] = {0, 0, apply_nonconsecutive, 0},
    [SDK_R_ODD] = {1, 1, apply_parity, 0},
    [SDK_R_EVEN] = {1, 1, apply_parity, 0},
    [SDK_R_WHITE] = {2, 2, apply_mark, 0},
    [SDK_R_BLACK] = {2, 2, apply_mark, 0},
    [SDK_R_X] = {2, 2, apply_mark, 0},
    [SDK_R_V] = {2, 2, apply_mark, 0},
    [SDK_R_LESS] = {2, 2, apply_mark, 0},
    [SDK_R_THERMO] = {2, 9, apply_thermo, 0},
    [SDK_R_ARROW] = {2, 9, apply_multi, arrow_feasible},
    [SDK_R_WHISPER] = {2, 9, apply_whisper, 0},
    [SDK_R_RENBAN] = {2, 9, apply_multi, renban_feasible},
    [SDK_R_SANDWICH] = {9, 9, apply_multi, sandwich_feasible},
    [SDK_R_LITTLEKILLER] = {1, 9, apply_multi, little_killer_feasible},
};

/* 规则清单也可能来自损坏的存档：任何越界都只标记 invalid，不读写越界 */
void rules_parse(Topo *t, const uint8_t *layout) {
  RuleSet *r = &t->rules;
  const uint8_t *q = layout + SDK_ITEMS_AT, *end = layout + SDK_LAYOUT_SIZE;
  while (q + 4 <= end && q[0] != SDK_R_END) {
    int kind = q[0], n = q[1], i, ok = kind < SDK_R_KIND_COUNT && q + 4 + n <= end;
    RuleItem *it;
    if (ok) ok = n >= kKinds[kind].min_n && n <= kKinds[kind].max_n;
    for (i = 0; ok && i < n; i++) ok = q[4 + i] < 81;
    if (!ok || r->nitem >= RULE_MAX_ITEMS) {
      r->invalid = 1;
      return;
    }
    it = &r->item[r->nitem];
    it->kind = (uint8_t)kind;
    it->n = (uint8_t)n;
    it->a = q[2];
    it->b = q[3];
    memcpy(it->cells, q + 4, (size_t)n);
    it->pair0 = (uint16_t)r->npair;
    it->multi = 0;
    r->nitem++;
    kKinds[kind].apply(t, r->nitem - 1);
    it->pair1 = (uint16_t)r->npair;
    q += 4 + n;
  }
}

int rules_item_feasible(const RuleItem *it, const uint16_t *dom) {
  int i;
  for (i = 0; i < it->n; i++)
    if (!dom[i]) return 0;
  return kKinds[it->kind].feasible ? kKinds[it->kind].feasible(it, dom) : 1;
}

/* 对一条多格约束逐个候选数检查：out[i] 为第 i 格仍有支撑的数字 */
static void item_filter(const RuleItem *it, const uint16_t *dom, uint16_t *out) {
  uint16_t d2[RULE_MAX_CELLS];
  int i, v;
  memcpy(d2, dom, sizeof(uint16_t) * (size_t)it->n);
  for (i = 0; i < it->n; i++) {
    out[i] = 0;
    if (pop16(dom[i]) == 1) {
      out[i] = rules_item_feasible(it, dom) ? dom[i] : 0;
      continue;
    }
    for (v = 1; v <= 9; v++)
      if (dom[i] & BIT(v)) {
        d2[i] = (uint16_t)BIT(v);
        if (rules_item_feasible(it, d2)) out[i] |= (uint16_t)BIT(v);
      }
    d2[i] = dom[i];
  }
}

/* ───────── 规则排除技巧 ─────────
 * 逐条检查规则清单：每个候选数都要能在这条规则内找到配合的填法，否则删去。
 * hint.digit 写入条目序号，界面据此高亮那条线 / 那个点。 */

static unsigned st_dom(const St *s, int c) { return s->g[c] ? BIT(s->g[c]) : s->c[c]; }

/* 一条二元关系两端各自没有支撑的候选数，记入 h；返回累计删减条数 */
static int pair_eliminate(const St *s, Hint *h, int p) {
  const RuleSet *r = &s->t->rules;
  const RulePair *pr = &r->pair[p];
  int side;
  for (side = 0; side < 2; side++) {
    int x = pr->cell[side], y = pr->cell[1 - side], v;
    unsigned other = st_dom(s, y), bad = 0;
    if (s->g[x]) continue;
    for (v = 1; v <= 9; v++)
      if ((s->c[x] & BIT(v)) && !(r->allow[pr->rel][side][v] & other)) bad |= BIT(v);
    h_elim(h, x, bad);
  }
  return h->ne;
}

static void cause_cell(const St *s, Hint *h, int c) { h_cause(h, c, s->g[c] ? 0 : s->c[c]); }

int t_rule(const St *s, Hint *h) {
  const RuleSet *r = &s->t->rules;
  int id, i, p;
  for (id = 0; id < r->nitem; id++) {
    const RuleItem *it = &r->item[id];
    h_reset(h, SDK_T_RULE);
    h->digit = id;
    if (it->n == 0) { /* 全盘规则：逐对给出，依据只有这两格 */
      for (p = it->pair0; p < it->pair1; p++)
        if (pair_eliminate(s, h, p)) {
          cause_cell(s, h, r->pair[p].cell[0]);
          cause_cell(s, h, r->pair[p].cell[1]);
          return 1;
        }
      continue;
    }
    if (it->n == 1 && !s->g[it->cells[0]])
      h_elim(h, it->cells[0], s->c[it->cells[0]] & ~r->cell_mask[it->cells[0]]);
    for (p = it->pair0; p < it->pair1; p++) pair_eliminate(s, h, p);
    if (it->multi) {
      uint16_t dom[RULE_MAX_CELLS], out[RULE_MAX_CELLS];
      for (i = 0; i < it->n; i++) dom[i] = (uint16_t)st_dom(s, it->cells[i]);
      item_filter(it, dom, out);
      for (i = 0; i < it->n; i++)
        if (!s->g[it->cells[i]]) h_elim(h, it->cells[i], dom[i] & ~out[i]);
    }
    if (h->ne) {
      for (i = 0; i < it->n; i++) cause_cell(s, h, it->cells[i]);
      return 1;
    }
  }
  return 0;
}

/* ───────── 冲突检查 ───────── */

void rules_conflicts(const Topo *t, const uint8_t *grid, uint8_t *hit) {
  const RuleSet *r = &t->rules;
  int c, k;
  for (c = 0; c < 81; c++)
    if (grid[c] && !(r->cell_mask[c] & BIT(grid[c]))) hit[c] = 1;
  for (k = 0; k < r->npair; k++) {
    const RulePair *p = &r->pair[k];
    int a = p->cell[0], b = p->cell[1];
    if (grid[a] && grid[b] && !(r->allow[p->rel][0][grid[a]] & BIT(grid[b]))) hit[a] = hit[b] = 1;
  }
  for (c = 0; c < r->nitem; c++) {
    const RuleItem *it = &r->item[c];
    uint16_t dom[RULE_MAX_CELLS];
    int full = it->multi;
    for (k = 0; k < it->n && full; k++) {
      int d = grid[it->cells[k]];
      dom[k] = (uint16_t)BIT(d);
      full = d > 0 && d <= 9;
    }
    if (full && !rules_item_feasible(it, dom))
      for (k = 0; k < it->n; k++) hit[it->cells[k]] = 1;
  }
}

/* ───────── 出题：从终盘长出规则 ─────────
 * 这些函数连同随机数的消耗顺序一起决定题目，改动须增加 SDK_GEN_VERSION（见 generate.c）。 */

typedef struct {
  uint8_t *lay;
  int at;
  uint8_t used[81]; /* 已被某条线占用的格（线之间不共用格子） */
} Items;

static void items_put(Items *it, int kind, int a, int b, const int *cells, int n) {
  int i;
  if (it->at + 4 + n >= SDK_LAYOUT_SIZE) return; /* 末尾始终留一个 0 作结束 */
  it->lay[it->at++] = (uint8_t)kind;
  it->lay[it->at++] = (uint8_t)n;
  it->lay[it->at++] = (uint8_t)a;
  it->lay[it->at++] = (uint8_t)b;
  for (i = 0; i < n; i++) it->lay[it->at++] = (uint8_t)cells[i];
}

/* 沿八邻格随机走一条线，每一步都要让规则在终盘上成立。成功返回格数，否则 0。 */
static int walk_line(Rng *rng, const uint8_t *sol, const uint8_t *used, int kind, int want,
                     int *cells) {
  int n = 1, sum = 0, lo, hi, i;
  int start = rng_int(rng, 81);
  if (used[start]) return 0;
  cells[0] = start;
  lo = hi = sol[start];
  while (n < want) {
    int opts[8], no = 0, dr, dc, r = cells[n - 1] / 9, c = cells[n - 1] % 9;
    for (dr = -1; dr <= 1; dr++)
      for (dc = -1; dc <= 1; dc++) {
        int q = (r + dr) * 9 + c + dc, v, ok = 1;
        if ((!dr && !dc) || r + dr < 0 || r + dr > 8 || c + dc < 0 || c + dc > 8 || used[q]) continue;
        for (i = 0; i < n && ok; i++) ok = cells[i] != q;
        if (!ok) continue;
        v = sol[q];
        switch (kind) {
          case SDK_R_THERMO: ok = v > sol[cells[n - 1]]; break;
          case SDK_R_WHISPER: ok = v - sol[cells[n - 1]] >= 5 || sol[cells[n - 1]] - v >= 5; break;
          case SDK_R_RENBAN:
            for (i = 0; i < n && ok; i++) ok = sol[cells[i]] != v;
            ok = ok && (v > hi ? v : hi) - (v < lo ? v : lo) < want;
            break;
          case SDK_R_ARROW: ok = sum + v <= sol[start]; break;
          default: break;
        }
        if (ok) opts[no++] = q;
      }
    if (!no) break;
    i = opts[rng_int(rng, no)];
    cells[n++] = i;
    if (kind == SDK_R_ARROW) sum += sol[i];
    if (sol[i] < lo) lo = sol[i];
    if (sol[i] > hi) hi = sol[i];
    if (kind == SDK_R_ARROW && sum == sol[start]) break;
  }
  if (kind == SDK_R_ARROW) return n >= 3 && sum == sol[start] ? n : 0;
  if (kind == SDK_R_RENBAN) return n >= 3 && hi - lo == n - 1 ? n : 0;
  return n >= 3 ? n : 0;
}

/* 线（温度计、箭头、耳语、连号）：随机走 5..8 条，互不共用格子 */
static void make_lines(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind) {
  int lines = 5 + rng_int(rng, 4), tries, got = 0, cells[9], i;
  (void)variant;
  for (tries = 0; tries < 3000 && got < lines; tries++) {
    int want = kind == SDK_R_ARROW ? 4 : kind == SDK_R_RENBAN ? 3 + rng_int(rng, 4) : 3 + rng_int(rng, 5);
    int n = walk_line(rng, sol, it->used, kind, want, cells);
    if (!n) continue;
    for (i = 0; i < n; i++) it->used[cells[i]] = 1;
    items_put(it, kind, 0, 0, cells, n);
    got++;
  }
}

/* 奇偶：随机 10..16 格标出奇偶 */
static void make_parity(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind) {
  int order[81], i, k = 10 + rng_int(rng, 7);
  (void)variant;
  (void)kind;
  shuffled_cells(rng, order);
  for (i = 0; i < k; i++) items_put(it, sol[order[i]] % 2 ? SDK_R_ODD : SDK_R_EVEN, 0, 0, order + i, 1);
}

/* 两格标记（黑白点、XV、不等号）：遍历上下左右相邻的格对，成立的按概率标出 */
static void make_marks(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind) {
  int a, k;
  (void)kind;
  for (a = 0; a < 81; a++)
    for (k = 0; k < 2; k++) {
      int b = k ? a + 9 : a + 1, x = sol[a], y, cells[2], mark = 0, pct = 0;
      if (k ? a >= 72 : a % 9 == 8) continue;
      y = sol[b];
      cells[0] = a;
      cells[1] = b;
      if (variant == SDK_KROPKI) {
        int w = x - y == 1 || y - x == 1, bl = x == 2 * y || y == 2 * x;
        if (w && bl) mark = rng_int(rng, 2) ? SDK_R_WHITE : SDK_R_BLACK;
        else if (w) mark = SDK_R_WHITE;
        else if (bl) mark = SDK_R_BLACK;
        pct = 60;
      } else if (variant == SDK_XV) {
        mark = x + y == 10 ? SDK_R_X : x + y == 5 ? SDK_R_V : 0;
        pct = 80;
      } else { /* 不等号：第一格是较小的那格 */
        mark = SDK_R_LESS;
        pct = 40;
        if (x > y) {
          cells[0] = b;
          cells[1] = a;
        }
      }
      if (mark && rng_int(rng, 100) < pct) items_put(it, mark, 0, 0, cells, 2);
    }
}

/* 三明治：每行每列算出 1 与 9 之间的和，按概率给出 */
static void make_sandwich(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind) {
  int cells[9], i, k;
  (void)variant;
  (void)kind;
  for (k = 0; k < 18; k++) {
    int p1 = -1, p9 = -1, sum = 0;
    for (i = 0; i < 9; i++) {
      cells[i] = k < 9 ? k * 9 + i : i * 9 + k - 9;
      if (sol[cells[i]] == 1) p1 = i;
      if (sol[cells[i]] == 9) p9 = i;
    }
    for (i = (p1 < p9 ? p1 : p9) + 1; i < (p1 < p9 ? p9 : p1); i++) sum += sol[cells[i]];
    if (rng_int(rng, 100) < 75) items_put(it, SDK_R_SANDWICH, sum, 0, cells, 9);
  }
}

/* 小杀手：从盘外沿斜线射入，给出斜线上的和。同一条斜线只取一个方向，3..8 格；
 * 盘外同一个位置只放一个提示 */
static void make_little_killer(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind) {
  int cand[64][3], nc = 0, want = 7 + rng_int(rng, 5), cells[9], d, i, k;
  uint8_t spot[121] = {0}; /* 盘外 11×11 的位置 */
  (void)variant;
  (void)kind;
  for (d = 0; d < 4; d++) {
    int dr = d < 2 ? 1 : -1, dc = d % 2 ? -1 : 1, r, c;
    for (r = 0; r < 9; r++)
      for (c = 0; c < 9; c++) {
        int n = 0, rr = r, cc = c;
        if (r - dr >= 0 && r - dr <= 8 && c - dc >= 0 && c - dc <= 8) continue; /* 起点要挨着盘边 */
        while (rr >= 0 && rr <= 8 && cc >= 0 && cc <= 8) {
          n++;
          rr += dr;
          cc += dc;
        }
        /* 反方向那一条与它相同：只保留向下（dr = 1）的，箭头放哪一端另行随机 */
        if (n < 3 || n > 8 || dr < 0) continue;
        cand[nc][0] = r * 9 + c;
        cand[nc][1] = d;
        cand[nc++][2] = n;
      }
  }
  for (k = 0; k < want && nc > 0; k++) {
    int j = rng_int(rng, nc), r = cand[j][0] / 9, c = cand[j][0] % 9;
    int dr = cand[j][1] < 2 ? 1 : -1, dc = cand[j][1] % 2 ? -1 : 1, n = cand[j][2], sum = 0;
    int rev = rng_int(rng, 2);
    int r0 = rev ? r + (n - 1) * dr : r, c0 = rev ? c + (n - 1) * dc : c;
    int at = (r0 - (rev ? -dr : dr) + 1) * 11 + c0 - (rev ? -dc : dc) + 1;
    if (spot[at]) {
      k--;
    } else {
      spot[at] = 1;
      for (i = 0; i < n; i++) {
        cells[rev ? n - 1 - i : i] = (r + i * dr) * 9 + c + i * dc;
        sum += sol[(r + i * dr) * 9 + c + i * dc];
      }
      items_put(it, SDK_R_LITTLEKILLER, sum, 0, cells, n);
    }
    cand[j][0] = cand[nc - 1][0];
    cand[j][1] = cand[nc - 1][1];
    cand[j][2] = cand[nc - 1][2];
    nc--;
  }
}

/* 每个规则玩法怎样出题。make 为空表示全盘规则：只写一条 kind，终盘直接在规则下随机填满 */
typedef struct {
  uint8_t kind;
  void (*make)(Rng *rng, const uint8_t *sol, Items *it, int variant, int kind);
} RuleVariantDef;

static const RuleVariantDef kVariants[SDK_VARIANT_COUNT] = {
    [SDK_ANTIKNIGHT] = {SDK_R_ANTIKNIGHT, 0},
    [SDK_ANTIKING] = {SDK_R_ANTIKING, 0},
    [SDK_NONCONSEC] = {SDK_R_NONCONSEC, 0},
    [SDK_ODDEVEN] = {SDK_R_ODD, make_parity},
    [SDK_KROPKI] = {SDK_R_WHITE, make_marks},
    [SDK_XV] = {SDK_R_X, make_marks},
    [SDK_INEQUALITY] = {SDK_R_LESS, make_marks},
    [SDK_THERMO] = {SDK_R_THERMO, make_lines},
    [SDK_ARROW] = {SDK_R_ARROW, make_lines},
    [SDK_WHISPER] = {SDK_R_WHISPER, make_lines},
    [SDK_RENBAN] = {SDK_R_RENBAN, make_lines},
    [SDK_SANDWICH] = {SDK_R_SANDWICH, make_sandwich},
    [SDK_LITTLEKILLER] = {SDK_R_LITTLEKILLER, make_little_killer},
};

void rules_make(int variant, Rng *rng, Topo *t, uint8_t *sol, uint8_t *layout) {
  const RuleVariantDef *def = &kVariants[variant];
  Items it;
  memset(&it, 0, sizeof it);
  it.lay = layout;
  it.at = SDK_ITEMS_AT;
  if (!def->make) {
    items_put(&it, def->kind, 0, 0, 0, 0);
    topo_build(t, variant, layout);
    while (solve_limited(t, 0, 1, sol, rng, 200000L) != 1) {
    }
    return;
  }
  topo_build(t, SDK_CLASSIC, 0);
  solve_limited(t, 0, 1, sol, rng, 0);
  def->make(rng, sol, &it, variant, def->kind);
  topo_build(t, variant, layout);
}

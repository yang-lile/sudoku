/* 人工技巧：唯一数、区块、数组、鱼、翼、唯一矩形、笼子，以及技巧的顺序与定级。
 * 链与网推理在 chains.c，规则排除在 rules.c。 */
#include "internal.h"

void h_reset(Hint *h, int tech) {
  h->tech = tech;
  h->cell = -1;
  h->digit = 0;
  h->ne = h->nc = h->nh = h->nk = h->nb = 0;
}

void h_elim(Hint *h, int cell, unsigned mask) {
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

void h_cause(Hint *h, int cell, unsigned mask) {
  int i;
  for (i = 0; i < h->nc; i++)
    if (h->cc[i] == cell) {
      h->cm[i] |= (uint16_t)mask;
      return;
    }
  h->cc[h->nc] = (uint8_t)cell;
  h->cm[h->nc++] = (uint16_t)mask;
}

void h_house(Hint *h, int hs) {
  int i;
  for (i = 0; i < h->nh; i++)
    if (h->hs[i] == hs) return;
  if (h->nh < 8) h->hs[h->nh++] = (uint8_t)hs;
}

void h_chain(Hint *h, int cell, int d, int on) {
  if (h->nk >= MAXK) return;
  h->kc[h->nk] = (int16_t)cell;
  h->kd[h->nk] = (uint8_t)d;
  h->ko[h->nk++] = (uint8_t)on;
}

void st_auto(St *s) {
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
int house_order(int i) {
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

/* ───────── 技巧顺序与定级 ───────── */

/* 技巧 → 难度层级（1..6） */
static int tier_of(int tech) {
  switch (tech) {
    case SDK_T_EXTRA_CANDIDATE:
    case SDK_T_HIDDEN_SINGLE:
    case SDK_T_NAKED_SINGLE:
    case SDK_T_CAGE:
    case SDK_T_RULE:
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

/* 每用一次技巧加的难度分（只用于同一难度内的排序） */
static const int16_t kWeight[SDK_T_COUNT] = {
    [SDK_T_NONE] = 0,           [SDK_T_EXTRA_CANDIDATE] = 0, [SDK_T_HIDDEN_SINGLE] = 1,
    [SDK_T_NAKED_SINGLE] = 2,   [SDK_T_LOCKED] = 12,         [SDK_T_NAKED_PAIR] = 15,
    [SDK_T_HIDDEN_PAIR] = 20,   [SDK_T_NAKED_TRIPLE] = 30,   [SDK_T_HIDDEN_TRIPLE] = 40,
    [SDK_T_NAKED_QUAD] = 50,    [SDK_T_HIDDEN_QUAD] = 60,    [SDK_T_XWING] = 45,
    [SDK_T_SWORDFISH] = 70,     [SDK_T_JELLYFISH] = 90,      [SDK_T_XYWING] = 50,
    [SDK_T_XYZWING] = 60,       [SDK_T_UNIQUE_RECT] = 65,    [SDK_T_BUG] = 65,
    [SDK_T_XCHAIN] = 80,        [SDK_T_XYCHAIN] = 85,        [SDK_T_AIC] = 120,
    [SDK_T_FORCING] = 160,      [SDK_T_CAGE] = 3,            [SDK_T_RULE45] = 10,
    [SDK_T_CAGE_PERM] = 25,     [SDK_T_VIRTUAL_CAGE] = 55,   [SDK_T_NET_CONTRA] = 200,
    [SDK_T_CELL_NET] = 220,     [SDK_T_UNIT_NET] = 220,      [SDK_T_DEEP_NET] = 400,
    [SDK_T_RULE] = 3,
};

/* 按由易到难的固定顺序找第一个命中的技巧；只尝试层级 ≤ max_tier 的。
 * 注意：链和网只认识区域内的关系（以及无马、无王的同区格），不认识线、点等规则；
 * 规则只通过 t_rule 参与。所以规则变体里有些题定级偏高或为超纲。 */
int find_hint(const St *s, Hint *h, int max_tier) {
  if (t_extra(s, h)) return 1;
  if (t_hidden_single(s, h)) return 1;
  if (t_naked_single(s, h)) return 1;
  if (t_rule(s, h)) return 1;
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

int grade_grid(const Topo *t, const uint8_t *grid, int max_tier, int32_t *info) {
  St s;
  s.t = t;
  memcpy(s.g, grid, 81);
  st_auto(&s);
  return grade_state(&s, max_tier, info);
}

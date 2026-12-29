/* 链（单数链、XY 链、交替推理链）、强制链与网推理。 */
#include "internal.h"

#define NN 1458 /* 链图节点数：81 格 × 9 数 × 真/假 */
#define NODE(c, d, on) ((((c) * 9 + (d) - 1) << 1) | (on))
#define NODE_CELL(n) (((n) >> 1) / 9)
#define NODE_DIGIT(n) (((n) >> 1) % 9 + 1)

/* —— 链 ——
 * 节点 = "某格的某候选数为真 / 为假"。
 *   真 → 假（弱链）：同格其他候选、同区域同数字
 *   假 → 真（强链）：双值格的另一个候选、区域内该数字仅剩的另一个位置
 * 从"a 为假"出发做广度优先搜索，到达"x 为真"说明 a、x 至少一个为真，
 * 于是同时被 a、x 排斥的候选都可以删掉。广度优先保证找到的是最短链。 */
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

int t_chain(const St *s, Hint *h, int mode) {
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
int t_forcing(const St *s, Hint *h) {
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

int t_net(const St *s, Hint *h, int depth) {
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

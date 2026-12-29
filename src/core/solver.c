/* 回溯求解：数解的个数、随机填满终盘。最少候选优先（MRV），计数时可加排除法剪枝。 */
#include "internal.h"

/* 按区域排除后可填的数字（不看笼子和规则） */
static unsigned bt_house_cand(const BT *b, int c) {
  unsigned u = 0;
  int k;
  for (k = 0; k < b->t->nch[c]; k++) u |= b->used[b->t->ch[c][k]];
  return ALL & ~u;
}

/* 可填的数字：区域、杀手笼子组合，以及规则变体的单格限制、区域外同区格和二元关系 */
unsigned bt_cand(const BT *b, int c) {
  const Topo *t = b->t;
  const RuleSet *r = &t->rules;
  unsigned u = bt_house_cand(b, c);
  int k;
  if (t->ncage && u) {
    int g = t->cage[c];
    u &= combo_union(t, b->cleft[g], b->csum[g], b->cused[g]);
  }
  if (r->nitem) {
    u &= r->cell_mask[c];
    for (k = 0; k < r->cell_nxpeers[c]; k++)
      if (b->g[r->cell_xpeers[c][k]]) u &= ~BIT(b->g[r->cell_xpeers[c][k]]);
    for (k = 0; k < r->cell_npairs[c] && u; k++) {
      const RulePair *p = &r->pair[r->cell_pairs[c][k] >> 1];
      int side = r->cell_pairs[c][k] & 1, other = p->cell[1 - side];
      u &= b->g[other] ? r->allow[p->rel][1 - side][b->g[other]] : r->can[p->rel][side];
    }
  }
  return u;
}

/* 多格约束：刚填了 c 之后，c 所在的每条约束是否还有解（空格按区域排除后的数字计）。
 * 只在填数时检查一次，不参与候选数计算：逐个候选数检查太慢，而填满时这里的检查是精确的。 */
static int bt_multi_ok(const BT *b, int c) {
  const RuleSet *r = &b->t->rules;
  int k, i;
  for (k = 0; k < r->cell_nmulti[c]; k++) {
    const RuleItem *it = &r->item[r->cell_multi[c][k]];
    uint16_t dom[RULE_MAX_CELLS];
    for (i = 0; i < it->n; i++) {
      int x = it->cells[i];
      dom[i] = (uint16_t)(b->g[x] ? BIT(b->g[x]) : bt_house_cand(b, x) & r->cell_mask[x]);
    }
    if (!rules_item_feasible(it, dom)) return 0;
  }
  return 1;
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

void bt_put(BT *b, int c, int d) {
  b->g[c] = (uint8_t)d;
  bt_flip(b, c, d, 1);
}

static void bt_unput(BT *b, int c) {
  bt_flip(b, c, b->g[c], -1);
  b->g[c] = 0;
}

/* 载入盘面；给定数字自相冲突时返回 0 */
int bt_init(BT *b, const Topo *t, const uint8_t *grid) {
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
  for (c = 0; c < 81; c++)
    if (t->rules.cell_nmulti[c] && !bt_multi_ok(b, c)) return 0;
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

void bt_rec(BT *b) {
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
    if (!b->t->rules.cell_nmulti[best] || bt_multi_ok(b, best)) bt_rec(b);
    bt_unput(b, best);
    if (b->count >= b->limit) return;
    if (b->max_nodes && b->nodes > b->max_nodes) return;
  }
}

int solve_limited(const Topo *t, const uint8_t *grid, int limit, uint8_t *solution, Rng *rng,
                  long max_nodes) {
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
int count_solutions(const Topo *t, const uint8_t *grid, int limit, uint8_t *solution) {
  BT b;
  if (!bt_init(&b, t, grid)) return 0;
  b.limit = limit < 1 ? 1 : limit;
  b.sol = solution;
  b.prune = 1;
  bt_rec(&b);
  return b.count;
}

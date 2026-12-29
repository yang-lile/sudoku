/* 拓扑：区域（行、列、宫与额外区域）、同区格、杀手笼子。规则清单交给 rules.c 解析。 */
#include "internal.h"

static void add_peer(Topo *t, int a, int b) {
  if (a == b || bits_get(&t->pb[a], b)) return;
  bits_set(&t->pb[a], b);
  t->peer[a][t->np[a]++] = (uint8_t)b;
}

void topo_add_peer(Topo *t, int a, int b) {
  RuleSet *r = &t->rules;
  if (a == b || bits_get(&t->pb[a], b)) return;
  if (t->np[a] >= SDK_MAX_PEERS || r->cell_nxpeers[a] >= RULE_CELL_XPEERS) {
    r->invalid = 1;
    return;
  }
  add_peer(t, a, b);
  r->cell_xpeers[a][r->cell_nxpeers[a]++] = (uint8_t)b;
}

static void topo_add(Topo *t, const uint8_t *cells) {
  memcpy(t->hc[t->nh++], cells, 9);
}

static void topo_add_box(Topo *t, int r0, int c0) {
  uint8_t c[9];
  int i;
  for (i = 0; i < 9; i++) c[i] = (uint8_t)((r0 + i / 3) * 9 + c0 + i % 3);
  topo_add(t, c);
}

unsigned combo_union(const Topo *t, int k, int s, unsigned used) {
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

void topo_build(Topo *t, int variant, const uint8_t *layout) {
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
        add_peer(t, i, q);
      }
    }
  if (variant == SDK_KILLER && layout) {
    topo_cages(t, layout);
    for (i = 0; i < 81; i++)
      for (j = 0; j < t->csz[t->cage[i]]; j++) {
        int q = t->ccell[t->cage[i]][j];
        add_peer(t, i, q);
      }
  }
  for (i = 0; i < 81; i++) t->rules.cell_mask[i] = ALL;
  if (variant >= SDK_ANTIKNIGHT && layout) rules_parse(t, layout);
}

int in_house(const Topo *t, int cell, int h) {
  int k;
  for (k = 0; k < t->nch[cell]; k++)
    if (t->ch[cell][k] == h) return 1;
  return 0;
}


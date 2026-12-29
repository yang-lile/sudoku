/* 对外接口：每个接口都先由 variant + layout 建好拓扑，再调用相应模块。 */
#include "internal.h"

int32_t sdk_topology(int32_t variant, const uint8_t *layout, uint8_t *houses) {
  Topo t;
  topo_build(&t, variant, layout);
  if (houses) memcpy(houses, t.hc, (size_t)t.nh * 9);
  return t.nh;
}

void sdk_peers(int32_t variant, const uint8_t *layout, uint8_t *out, uint8_t *n) {
  Topo t;
  int c;
  topo_build(&t, variant, layout);
  for (c = 0; c < 81; c++) {
    n[c] = t.np[c];
    memcpy(out + c * SDK_MAX_PEERS, t.peer[c], t.np[c]);
  }
}

int32_t sdk_layout_ok(int32_t variant, const uint8_t *layout) {
  Topo t;
  topo_build(&t, variant, layout);
  return !t.rules.invalid;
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
  rules_conflicts(&t, grid, hit);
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
  if (family < 0 || family >= SDK_VARIANT_COUNT || family == SDK_FAMILY_RANDOM || level < 1 ||
      level > SDK_LEVEL_MAX)
    return -1;
  /* 入门、初级希望题面松一些 */
  if (family != SDK_KILLER) need = level == 1 ? floor_high(family) - 4 : level == 2 ? floor_high(family) - 8 : 0;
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

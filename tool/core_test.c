/* 原生自测：cc -O2 -Isrc src/sudoku_core.c tool/core_test.c -o /tmp/core_test && /tmp/core_test */
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <stdlib.h>
#include "sudoku_core.h"

static double now(void) { return (double)clock() / CLOCKS_PER_SEC; }

/* 用 sdk_hint 一步步解到底，检查每一步都不与答案矛盾 */
static int solve_by_hints(int variant, const uint8_t *puz, const uint8_t *sol, int *maxtech) {
  uint8_t g[81];
  uint16_t c[81];
  int32_t out[SDK_HINT_CAP];
  int steps = 0, i, left = 0;
  memcpy(g, puz, 81);
  sdk_auto_candidates(variant, g, c);
  for (i = 0; i < 81; i++) left += !g[i];
  while (left) {
    int n = sdk_hint(variant, g, c, out, SDK_HINT_CAP), ne, k;
    if (!n || ++steps > 4000) return -1;
    if (out[0] > *maxtech) *maxtech = out[0];
    ne = out[3];
    for (k = 0; k < ne; k++) {
      int cell = out[7 + 2 * k], m = out[8 + 2 * k];
      if (m & (1 << sol[cell])) return -2; /* 删掉了正确答案 */
      c[cell] &= (uint16_t)~m;
    }
    if (out[1] >= 0) {
      if (sol[out[1]] != out[2]) return -3; /* 填错 */
      g[out[1]] = (uint8_t)out[2];
      sdk_auto_candidates(variant, g, c + 0); /* 简化：重算后再套用历史删减不必要，仅测试正确性 */
      left--;
    }
  }
  return steps;
}

int main(int argc, char **argv) {
  static const char *vn[] = {"classic", "diagonal", "windoku", "centerdot", "asterisk", "percent"};
  int rounds = argc > 1 ? atoi(argv[1]) : 20, v, lv, r, fail = 0;
  for (v = 0; v < SDK_VARIANT_COUNT; v++)
    for (lv = 1; lv <= 5; lv++) {
      int hit = 0, givens = 0, attempts = 0, bad = 0;
      double t0 = now(), worst = 0;
      for (r = 0; r < rounds; r++) {
        uint8_t p[81], s[81];
        int32_t info[4 + SDK_T_COUNT];
        int i, mt = 0, st;
        double t1 = now(), dt;
        int got = sdk_generate(v, lv, (uint64_t)(v * 1000003 + lv * 7919 + r), p, s, info);
        dt = now() - t1;
        if (dt > worst) worst = dt;
        hit += got == lv;
        attempts += info[3 + SDK_T_COUNT];
        for (i = 0; i < 81; i++) givens += p[i] != 0;
        if (sdk_count_solutions(v, p, 2, 0) != 1) bad++;
        if (sdk_grade(v, p, 0) != got) bad++;
        st = solve_by_hints(v, p, s, &mt);
        if (st < 0) { bad++; printf("  !! hint-solve failed code=%d v=%d lv=%d r=%d\n", st, v, lv, r); }
      }
      fail += bad;
      printf("%-9s L%d  命中 %2d/%d  平均提示数 %.1f  平均尝试 %.1f  平均 %.0fms  最慢 %.0fms  异常 %d\n",
             vn[v], lv, hit, rounds, (double)givens / rounds, (double)attempts / rounds,
             (now() - t0) * 1000 / rounds, worst * 1000, bad);
    }
  printf(fail ? "FAILED: %d\n" : "ALL OK\n", fail);
  return fail != 0;
}

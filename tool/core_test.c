/* C 核心批量自测与分布统计。
 *   cc -O2 -std=c99 -Isrc src/core/?*.c tool/core_test.c -o build/core_test
 *   build/core_test [每个题族的题数，默认 200] [quick：跳过按难度查找] [分几份 第几份]
 * 对每道题检查：唯一解、答案合法、逐步提示不与答案矛盾、序列号往返。 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "sudoku_core.h"

static double now(void) { return (double)clock() / CLOCKS_PER_SEC; }

/* 按提示走到底。返回 1 解完、0 技巧不够、负数为错误 */
static int solve_by_hints(int v, const uint8_t *lay, const uint8_t *puz, const uint8_t *sol) {
  uint8_t g[81];
  uint16_t c[81], a[81];
  int32_t out[SDK_HINT_CAP];
  int steps = 0, i, k, left = 0;
  memcpy(g, puz, 81);
  sdk_auto_candidates(v, lay, g, c);
  for (i = 0; i < 81; i++) left += !g[i];
  while (left) {
    if (!sdk_hint(v, lay, g, c, out, SDK_HINT_CAP)) return 0;
    if (++steps > 4000) return -1;
    for (k = 0; k < out[3]; k++) {
      int cell = out[8 + 2 * k], m = out[9 + 2 * k];
      if (m & (1 << sol[cell])) return -2; /* 删掉了正确答案 */
      c[cell] &= (uint16_t)~m;
    }
    if (out[1] >= 0) {
      if (sol[out[1]] != out[2]) return -3; /* 填错 */
      g[out[1]] = (uint8_t)out[2];
      sdk_auto_candidates(v, lay, g, a);
      for (i = 0; i < 81; i++) c[i] &= a[i];
      left--;
    }
  }
  return 1;
}

int main(int argc, char **argv) {
  static const char *names[] = {"classic",  "diagonal", "windoku",  "centerdot", "asterisk", "percent",
                                "jigsaw",   "killer",   "-",        "antiknight", "antiking", "nonconsec",
                                "oddeven",  "kropki",   "xv",       "inequality", "thermo",   "arrow",
                                "whisper",  "renban",   "sandwich", "littlekill"};
  int n = argc > 1 ? atoi(argv[1]) : 200, f, i, k, fail = 0;
  /* 第三、四个参数：分成几份、跑第几份（从 0 起），供 CI 并行；第 0 份另跑规则清单和随机摆放 */
  int parts = argc > 4 ? atoi(argv[3]) : 1, part = argc > 4 ? atoi(argv[4]) : 0;
  if (n < 1 || parts < 1 || part < 0 || part >= parts) return 2;
  uint8_t p[81], s[81], lay[SDK_LAYOUT_SIZE];
  for (f = 0; f < SDK_VARIANT_COUNT; f++) {
    int lv[SDK_LEVEL_MAX + 1] = {0}, givens = 0, bad = 0;
    if (f == SDK_FAMILY_RANDOM || f % parts != part) continue;
    double make = 0, slow = 0;
    for (i = 0; i < n; i++) {
      char text[SDK_SERIAL_CAP];
      int32_t fam;
      uint64_t num;
      int g, r;
      double t = now(), dt;
      sdk_make(f, (uint64_t)i, p, s, lay);
      dt = now() - t;
      make += dt;
      if (dt > slow) slow = dt;
      for (k = 0; k < 81; k++) givens += p[k] != 0;
      if (!sdk_layout_ok(f, lay)) {
        bad++;
        printf("  !! %s #%d 规则清单超出容量或格式错误\n", names[f], i);
      }
      g = sdk_grade(f, lay, p, 0);
      if (g < 0 || sdk_conflicts(f, lay, s, 0)) {
        bad++;
        printf("  !! %s #%d 不是唯一解或答案非法\n", names[f], i);
        continue;
      }
      lv[g]++;
      r = solve_by_hints(f, lay, p, s);
      if (r < 0 || (r == 1) != (g > 0)) {
        bad++;
        printf("  !! %s #%d 提示出错 %d (等级 %d)\n", names[f], i, r, g);
      }
      sdk_serial_encode(f, (uint64_t)i, text);
      if (sdk_serial_decode(text, &fam, &num) != 1 || fam != f || num != (uint64_t)i) bad++;
    }
    fail += bad;
    printf("%-10s 入门 %5.1f%% 初级 %5.1f%% 中级 %5.1f%% 高级 %5.1f%% 专家 %5.1f%% 大师 %5.1f%% 超纲 %5.1f%% | "
           "提示数 %.1f | 出题 %.2fms 最慢 %.0fms | 异常 %d\n", names[f],
           100.0 * lv[1] / n, 100.0 * lv[2] / n, 100.0 * lv[3] / n, 100.0 * lv[4] / n,
           100.0 * lv[5] / n, 100.0 * lv[6] / n, 100.0 * lv[0] / n, (double)givens / n, make * 1000 / n, slow * 1000, bad);
    fflush(stdout);
  }
  if (part == 0) { /* 损坏的规则清单必须被 sdk_layout_ok 拒绝，且其余接口不越界 */
    static const uint8_t broken[][6] = {
        {SDK_R_KIND_COUNT, 0, 0, 0, 0, 0}, /* 未知种类 */
        {SDK_R_ODD, 2, 0, 0, 3, 4},        /* 奇偶只能标一格 */
        {SDK_R_X, 2, 0, 0, 5, 81},         /* 格号越界 */
        {SDK_R_SANDWICH, 1, 0, 0, 7, 0},   /* 三明治要整行 9 格 */
    };
    for (k = 0; k < (int)(sizeof broken / sizeof broken[0]); k++) {
      memset(lay, 0, sizeof lay);
      memcpy(lay + SDK_ITEMS_AT, broken[k], sizeof broken[k]);
      if (sdk_layout_ok(SDK_THERMO, lay)) {
        fail++;
        printf("  !! 损坏的规则清单 #%d 没有被拒绝\n", k);
      }
      sdk_count_solutions(SDK_THERMO, lay, p, 2, 0);
    }
    memset(lay, 0xFF, sizeof lay); /* 清单永不结束：每条都是未知种类 */
    if (sdk_layout_ok(SDK_THERMO, lay)) fail++;
    memset(lay, 0, sizeof lay); /* 太多条目：超出容量 */
    for (i = 0, k = SDK_ITEMS_AT; k + 5 < SDK_LAYOUT_SIZE; i++, k += 5) {
      lay[k] = SDK_R_ODD;
      lay[k + 1] = 1;
      lay[k + 4] = (uint8_t)(i % 81);
    }
    if (sdk_layout_ok(SDK_ODDEVEN, lay)) {
      fail++;
      puts("  !! 超出容量的规则清单没有被拒绝");
    }
  }
  if (part == 0) {
    int none[82] = {0}, one[82] = {0}, many[82] = {0}, cap = 0;
    double t = now(), slow = 0;
    for (i = 0; i < n * 10; i++) {
      double t1 = now();
      int c = sdk_make(SDK_FAMILY_RANDOM, (uint64_t)i, p, s, lay), g = 0;
      if (now() - t1 > slow) slow = now() - t1;
      for (k = 0; k < 81; k++) g += p[k] != 0;
      if (c == 0) none[g]++;
      else if (c == 1) one[g]++;
      else many[g]++;
      cap += c == SDK_SOLUTION_CAP;
    }
    printf("随机摆放 %d 个，平均 %.2fms，最慢 %.0fms，达到计数上限 %d\n", n * 10,
           (now() - t) * 100 / n, slow * 1000, cap);
    for (k = 0; k < 82; k++)
      if (none[k] + one[k] + many[k])
        printf("  %2d 个数字：无解 %6d  唯一解 %4d  多解 %6d\n", k, none[k], one[k], many[k]);
  }
  if (argc > 2) { /* 第二个参数：跳过较慢的按难度查找 */
    printf(fail ? "FAILED: %d\n" : "ALL OK\n", fail);
    return fail != 0;
  }
  puts("按难度查找（每级 20 次）：");
  for (f = 0; f < SDK_VARIANT_COUNT; f++) {
    int level;
    if (f == SDK_FAMILY_RANDOM) continue;
    printf("  %-9s", names[f]);
    for (level = 1; level <= SDK_LEVEL_MAX; level++) {
      int hit = 0;
      double t = now(), slow = 0;
      for (i = 0; i < 20; i++) {
        uint64_t num;
        double t1 = now();
        hit += sdk_find(f, level, (uint64_t)i * 1000003u, 400, &num, p, s, lay, 0) == level;
        if (now() - t1 > slow) slow = now() - t1;
      }
      printf(" L%d %d/20 %.0f/%.0fms", level, hit, (now() - t) * 50, slow * 1000);
    }
    puts("");
    fflush(stdout);
  }
  printf(fail ? "FAILED: %d\n" : "ALL OK\n", fail);
  return fail != 0;
}

/* 为每种技巧找一个示例局面，生成 lib/src/data/examples.dart。
 * 示例 = 序列号 + 从题面开始应用的提示步数；下一步提示正好用到这个技巧。
 * 回放方式必须和 App 的 SudokuCore.replay 一致（先删候选数，填数后与自动候选数取交集）。
 *   cc -O2 -std=c99 -Isrc src/sudoku_core.c tool/examples.c -o build/examples
 *   build/examples > lib/src/data/examples.dart
 * 改了出题或技巧引擎（SDK_GEN_VERSION / SDK_GRADE_VERSION）后需要重新生成。 */
#include <stdio.h>
#include <string.h>
#include <time.h>
#include "sudoku_core.h"

static int found[SDK_T_COUNT], fam_of[SDK_T_COUNT], steps_of[SDK_T_COUNT], len_of[SDK_T_COUNT], pri_of[SDK_T_COUNT];
static uint64_t num_of[SDK_T_COUNT];

/* 讲解的长度（链节点数 + 网事件数），同一技巧优先选短的 */
static int length_of(const int32_t *out) {
  int ne = out[3], nc = out[4], nh = out[5], nk = out[6], nb = out[7], p, i, n = nk;
  p = 8 + 2 * ne + 2 * nc + nh + 3 * nk;
  for (i = 0; i < nb; i++) {
    n += out[p + 3];
    p += 4 + 4 * out[p + 3];
  }
  return n;
}

static void scan(int fam, uint64_t num) {
  uint8_t p[81], s[81], lay[SDK_LAYOUT_SIZE], g[81];
  uint16_t c[81], a[81];
  int32_t out[SDK_HINT_CAP];
  int step, i, k;
  sdk_make(fam, num, p, s, lay);
  memcpy(g, p, 81);
  sdk_auto_candidates(fam, lay, g, c);
  for (step = 0; step < 400; step++) {
    int t, len;
    if (!sdk_hint(fam, lay, g, c, out, SDK_HINT_CAP)) return;
    t = out[0];
    len = length_of(out);
    /* 标准数独最好懂，其次是其他玩法，杀手只用于笼子技巧；同等条件下讲解越短越好 */
    int pri = fam == SDK_CLASSIC ? 0 : fam == SDK_KILLER ? 2 : 1;
    if (t >= SDK_T_CAGE && t <= SDK_T_VIRTUAL_CAGE) pri = fam == SDK_KILLER ? 0 : 9;
    if (pri < 9 && (!found[t] || pri < pri_of[t] || (pri == pri_of[t] && len < len_of[t])) &&
        (t < SDK_T_XCHAIN || t > SDK_T_AIC || len <= 10)) {
      pri_of[t] = pri;
      found[t] = 1;
      fam_of[t] = fam;
      num_of[t] = num;
      steps_of[t] = step;
      len_of[t] = len;
    }
    for (k = 0; k < out[3]; k++) c[out[8 + 2 * k]] &= (uint16_t)~out[9 + 2 * k];
    if (out[1] >= 0) {
      g[out[1]] = (uint8_t)out[2];
      sdk_auto_candidates(fam, lay, g, a);
      for (i = 0; i < 81; i++) c[i] &= a[i];
    }
    if (!memchr(g, 0, 81)) return;
  }
}

int main(void) {
  clock_t t0 = clock();
  int f, t, missing;
  uint64_t n, total = 0;
#define ELAPSED ((double)(clock() - t0) / CLOCKS_PER_SEC)
  for (n = 0; ELAPSED < 25; n++, total++) scan(SDK_CLASSIC, n);
  for (n = 0; ELAPSED < 32; n++, total++) scan(SDK_KILLER, n);
  /* 标准数独里太少见的技巧，到其他玩法里找 */
  for (n = 0; ELAPSED < 55; n++) {
    for (missing = 0, t = 2; t < SDK_T_COUNT; t++) missing += !found[t] && t != SDK_T_UNIQUE_RECT && t != SDK_T_BUG;
    if (!missing) break;
    for (f = 1; f < SDK_JIGSAW; f++, total++) scan(f, n);
  }
  n = total;
  puts("// 由 tool/examples.c 生成，不要手改。");
  puts("// 每种技巧的示例：序列号 + 从题面开始应用的提示步数，下一步正好用到这个技巧。");
  puts("");
  puts("const Map<int, (String, int)> kTechniqueExamples = {");
  for (t = 1; t < SDK_T_COUNT; t++) {
    char serial[SDK_SERIAL_CAP];
    if (!found[t]) {
      fprintf(stderr, "技巧 %d 没有找到示例\n", t);
      continue;
    }
    sdk_serial_encode(fam_of[t], num_of[t], serial);
    printf("  %d: ('%s', %d),\n", t, serial, steps_of[t]);
  }
  puts("};");
  fprintf(stderr, "扫描 %llu 题，%.1f 秒\n", (unsigned long long)n, (double)(clock() - t0) / CLOCKS_PER_SEC);
  return 0;
}
